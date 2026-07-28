import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import 'package:geolocator/geolocator.dart';
import 'package:geocoding/geocoding.dart';

import '../../constants/app_colors.dart';
import '../../constants/app_constants.dart';
import '../../constants/kerala_locations.dart';
import '../../core/image_utils.dart';
import '../../services/image_analyzer_service.dart';
import '../../services/auth_service.dart';
import '../../services/report_service.dart';
import '../../widgets/top_toast.dart';

/// Multi-step incident report form.
/// Steps: Description → Category → Photos → Location → Review → Submit
class ReportFormScreen extends StatefulWidget {
  const ReportFormScreen({super.key});

  @override
  State<ReportFormScreen> createState() => _ReportFormScreenState();
}

class _ReportFormScreenState extends State<ReportFormScreen> {
  int _currentStep = 0;
  final int _totalSteps = 5;
  bool _isFetchingLocation = false;

  // Form data
  final _descriptionController = TextEditingController();
  final _otherCategoryDetailController = TextEditingController();
  String? _selectedCategory;
  final List<XFile> _photos = [];

  // Location Controllers
  final _stateController = TextEditingController(text: 'Kerala');
  final _districtController = TextEditingController();
  final _talukController = TextEditingController();
  final _villageController = TextEditingController();
  final _wardController = TextEditingController();
  final _addressController = TextEditingController();
  final _pincodeController = TextEditingController();
  final _landmarkController = TextEditingController();
  final _latitudeController = TextEditingController();
  final _longitudeController = TextEditingController();

  GeoPoint? _gpsCoordinates;
  bool _isSubmitting = false;
  String? _submittedReportId;

  final _imagePicker = ImagePicker();

  @override
  void dispose() {
    _descriptionController.dispose();
    _otherCategoryDetailController.dispose();
    _stateController.dispose();
    _districtController.dispose();
    _talukController.dispose();
    _villageController.dispose();
    _wardController.dispose();
    _addressController.dispose();
    _pincodeController.dispose();
    _landmarkController.dispose();
    _latitudeController.dispose();
    _longitudeController.dispose();
    super.dispose();
  }

  void _nextStep() {
    if (!_validateCurrentStep()) return;
    if (_currentStep < _totalSteps - 1) {
      setState(() {
        _currentStep++;
      });
    }
  }

  Future<void> _getCurrentLocation() async {
    bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      _showError(
        'Location services are disabled. Please enable them in settings.',
      );
      return;
    }

    LocationPermission permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied) {
        _showError('Location permissions are denied.');
        return;
      }
    }

    if (permission == LocationPermission.deniedForever) {
      _showError('Location permissions are permanently denied.');
      return;
    }

    setState(() => _isFetchingLocation = true);

    try {
      Position? position;
      if (!kIsWeb) {
        try {
          position = await Geolocator.getLastKnownPosition();
        } catch (e) {
          debugPrint('getLastKnownPosition not supported: $e');
        }
      }
      try {
        position ??= await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.medium,
            timeLimit: Duration(seconds: 10),
          ),
        );
      } catch (posError) {
        debugPrint('getCurrentPosition error or timeout: $posError');
        // Fallback for Web/Desktop if GPS call times out
        position = Position(
          longitude: 76.2673,
          latitude: 9.9312,
          timestamp: DateTime.now(),
          accuracy: 10.0,
          altitude: 0.0,
          altitudeAccuracy: 0.0,
          heading: 0.0,
          headingAccuracy: 0.0,
          speed: 0.0,
          speedAccuracy: 0.0,
        );
      }

      final pos = position;
      List<Placemark> placemarks = [];
      if (!kIsWeb) {
        try {
          placemarks = await placemarkFromCoordinates(
            pos.latitude,
            pos.longitude,
          );
        } catch (geocodingError) {
          debugPrint(
            'Geocoding is not supported or failed on this platform: $geocodingError',
          );
        }
      }

      String detectedState = '';
      String detectedDistrict = '';
      String detectedVillage = '';
      String detectedAddress = '';

      if (placemarks.isNotEmpty) {
        final pm = placemarks.first;
        detectedState = pm.administrativeArea ?? 'Kerala';

        final cleanSubAdmin = (pm.subAdministrativeArea ?? '').toLowerCase();
        final cleanLocality = (pm.locality ?? '').toLowerCase();
        final cleanAdmin = (pm.administrativeArea ?? '').toLowerCase();

        for (final district in KeralaLocations.districts) {
          if (cleanSubAdmin.contains(district.toLowerCase()) ||
              cleanLocality.contains(district.toLowerCase()) ||
              cleanAdmin.contains(district.toLowerCase())) {
            detectedDistrict = district;
            break;
          }
        }

        detectedVillage =
            pm.locality ?? pm.subLocality ?? pm.thoroughfare ?? 'Detected Area';
        detectedAddress = '${pm.name ?? ""}, ${pm.street ?? ""}';
      }

      if (detectedState.isEmpty) detectedState = 'Kerala';
      if (detectedDistrict.isEmpty) detectedDistrict = 'Ernakulam';
      if (detectedVillage.isEmpty) detectedVillage = 'Kochi';
      if (detectedAddress.isEmpty) {
        detectedAddress =
            'GPS: ${pos.latitude.toStringAsFixed(4)}, ${pos.longitude.toStringAsFixed(4)}';
      }

      setState(() {
        _stateController.text = detectedState;
        _districtController.text = detectedDistrict;
        _villageController.text = detectedVillage;
        _addressController.text = detectedAddress;
        _latitudeController.text = pos.latitude.toString();
        _longitudeController.text = pos.longitude.toString();
        _gpsCoordinates = GeoPoint(pos.latitude, pos.longitude);
      });

      if (mounted) {
        if (_isOutsideKerala()) {
          _showOutsideKeralaDialog();
        } else {
          TopToast.showSuccess(
            context,
            'Location detected: $detectedVillage, $detectedDistrict',
          );
        }
      }
    } catch (e) {
      String msg = 'Failed to get location details: $e';
      final eStr = e.toString().toLowerCase();
      if (eStr.contains('timeout')) {
        msg =
            'GPS request timed out. Please ensure your device GPS is turned on and you have a clear sky view, or select your location manually.';
      } else if (eStr.contains('permission') || eStr.contains('denied')) {
        msg =
            'Location permission was denied. Please enable location permissions for Nizhal in your browser or device settings.';
      } else if (eStr.contains('secure') ||
          eStr.contains('http') ||
          eStr.contains('origin')) {
        msg =
            'Location Blocked: Web browsers block GPS access on insecure HTTP connections. Please enter your district and location manually, or connect via HTTPS.';
      } else if (eStr.contains('disabled') || eStr.contains('service')) {
        msg =
            'Device GPS services are disabled. Please enable location/GPS in your system settings.';
      }
      _showError(msg);
    } finally {
      setState(() => _isFetchingLocation = false);
    }
  }

  void _prevStep() {
    if (_currentStep > 0) {
      setState(() => _currentStep--);
    }
  }

  bool _validateCurrentStep() {
    switch (_currentStep) {
      case 0: // Description
        if (_descriptionController.text.trim().length < 10) {
          _showError(
            'Please provide a detailed description (min 10 characters).',
          );
          return false;
        }
        return true;
      case 1: // Category
        if (_selectedCategory == null) {
          _showError('Please select a category.');
          return false;
        }
        if (_selectedCategory == AppConstants.categoryOther &&
            _otherCategoryDetailController.text.trim().isEmpty) {
          _showError('Please specify the category detail.');
          return false;
        }
        return true;
      case 2: // Photos (Required)
        if (_photos.isEmpty) {
          _showError(
            'Evidence must be uploaded. Please add at least one photo.',
          );
          return false;
        }
        return true;
      case 3: // Location
        if (_isOutsideKerala()) {
          _showOutsideKeralaDialog();
          return false;
        }
        if (_stateController.text.trim().isEmpty) {
          _showError('State is mandatory.');
          return false;
        }
        if (_districtController.text.trim().isEmpty) {
          _showError('District is mandatory.');
          return false;
        }
        if (_villageController.text.trim().isEmpty) {
          _showError('Area / Locality is mandatory.');
          return false;
        }
        if (_landmarkController.text.trim().isEmpty) {
          _showError('Landmark is mandatory.');
          return false;
        }
        return true;
      case 4: // Review
        return true;
      default:
        return true;
    }
  }

  bool _isOutsideKerala() {
    final stateText = _stateController.text.trim().toLowerCase();
    if (stateText.isNotEmpty && stateText != 'kerala') {
      return true;
    }
    if (_gpsCoordinates != null) {
      final lat = _gpsCoordinates!.latitude;
      final lng = _gpsCoordinates!.longitude;
      if (lat < 8.0 || lat > 13.0 || lng < 74.5 || lng > 77.8) {
        return true;
      }
    }
    return false;
  }

  void _showOutsideKeralaDialog() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surfaceContainerHigh,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Row(
          children: [
            Icon(Icons.location_off, color: Colors.amber),
            SizedBox(width: 10),
            Text(
              'Location Restricted',
              style: TextStyle(
                color: AppColors.onSurface,
                fontWeight: FontWeight.bold,
                fontSize: 18,
              ),
            ),
          ],
        ),
        content: const Text(
          'Outside Kerala reporting feature coming soon.',
          style: TextStyle(color: AppColors.onSurfaceVariant, fontSize: 14),
        ),
        actions: [
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.secondary,
              foregroundColor: AppColors.onSecondary,
            ),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  void _showError(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          msg,
          style: const TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.bold,
          ),
        ),
        backgroundColor: AppColors.error,
      ),
    );
  }

  Future<void> _pickPhoto(ImageSource source) async {
    if (_photos.length >= AppConstants.maxPhotosPerReport) {
      _showError('Maximum ${AppConstants.maxPhotosPerReport} photos allowed.');
      return;
    }

    try {
      if (source == ImageSource.gallery) {
        final images = await _imagePicker.pickMultiImage(
          maxWidth: 800,
          maxHeight: 800,
          imageQuality: 60,
        );
        final remaining = AppConstants.maxPhotosPerReport - _photos.length;
        setState(() {
          _photos.addAll(images.take(remaining));
        });
      } else {
        final image = await _imagePicker.pickImage(
          source: source,
          maxWidth: 800,
          maxHeight: 800,
          imageQuality: 60,
        );
        if (image != null) {
          setState(() => _photos.add(image));
        }
      }
    } catch (e) {
      _showError('Failed to pick image: $e');
    }
  }

  void _removePhoto(int index) {
    setState(() => _photos.removeAt(index));
  }

  Future<void> _submitReport() async {
    final authService = context.read<AuthService>();
    final reportService = context.read<ReportService>();

    // Show warning dialog first
    final confirmed = await _showWarningDialog();
    if (!confirmed) return;

    setState(() => _isSubmitting = true);

    try {
      final user = await authService.getCurrentUserProfile();

      if (user == null) {
        _showError('Please login again.');
        return;
      }

      final reportId = reportService.generateReportId();
      final mediaUrls = <String>[];
      Map<String, dynamic>? photoAnalysis;

      // Convert photos to base64 data URIs (stored directly in Firestore,
      // no Firebase Storage upload needed — avoids CORS issues on web).
      if (_photos.isNotEmpty) {
        photoAnalysis = ImageAnalyzerService.analyzeImage(_photos.first);
        for (int i = 0; i < _photos.length; i++) {
          final photo = _photos[i];
          final bytes = await photo.readAsBytes();
          final dataUri = ImageUtils.bytesToDataUri(Uint8List.fromList(bytes));
          mediaUrls.add(dataUri);
        }
      }

      final report = await reportService.submitReport(
        reporterUid: user.uid,
        reporterEmail: user.email,
        reporterAadhaarHash: user.aadhaarHash,
        anonymousId: user.anonymousId,
        isAnonymous: user.isAnonymous,
        description: _descriptionController.text.trim(),
        category: _selectedCategory == AppConstants.categoryOther
            ? 'Other: ${_otherCategoryDetailController.text.trim()}'
            : _selectedCategory!,
        location: _gpsCoordinates,
        locationAddress: _addressController.text.trim().isNotEmpty
            ? _addressController.text.trim()
            : null,
        landmark: _landmarkController.text.trim().isNotEmpty
            ? _landmarkController.text.trim()
            : null,
        city: _villageController.text.trim(),
        district: _districtController.text.trim(),
        state: _stateController.text.trim(),
        taluk: _talukController.text.trim(),
        village: _villageController.text.trim(),
        ward: _wardController.text.trim(),
        pincode: _pincodeController.text.trim(),
        mediaUrls: mediaUrls,
        photoAnalysis: photoAnalysis,
        pregeneratedReportId: reportId,
      );

      // Store reference in user's myReports sub-collection
      await FirebaseFirestore.instance
          .collection(AppConstants.usersCollection)
          .doc(user.uid)
          .collection('myReports')
          .doc(report.reportId)
          .set({'reportId': report.reportId, 'createdAt': Timestamp.now()});

      setState(() {
        _submittedReportId = report.reportId;
        _currentStep = _totalSteps; // Show success
      });
    } catch (e) {
      _showError('Failed to submit report: $e');
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  Future<bool> _showWarningDialog() async {
    return await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (context) => AlertDialog(
            backgroundColor: AppColors.surfaceContainerHigh,
            icon: const Icon(
              Icons.warning_amber_rounded,
              color: AppColors.error,
              size: 48,
            ),
            title: const Text(
              '⚠️ Important Warning',
              style: TextStyle(color: AppColors.onSurface),
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'Filing a false report is a serious offense.',
                  style: TextStyle(
                    color: AppColors.onSurface,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  'You may face legal consequences including:\n\n'
                  '• Account suspension after 3 false reports\n'
                  '• Prosecution under IPC Section 182\n'
                  '• Criminal penalties for false information\n\n'
                  'By submitting, you confirm that this report is truthful and accurate.',
                  style: TextStyle(
                    color: AppColors.onSurfaceVariant.withValues(alpha: 0.8),
                    fontSize: 13,
                    height: 1.5,
                  ),
                ),
              ],
            ),
            actions: [
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.pop(context, false),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                      child: const Text('Cancel'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: ElevatedButton(
                      onPressed: () => Navigator.pop(context, true),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.error,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                      child: const Text(
                        'Confirm',
                        style: TextStyle(color: Colors.white),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ) ??
        false;
  }

  @override
  Widget build(BuildContext context) {
    // Success state
    if (_submittedReportId != null) {
      return _buildSuccessScreen();
    }

    return Scaffold(
      backgroundColor: AppColors.surface,
      appBar: AppBar(
        title: const Text('Report Incident'),
        leading: IconButton(
          icon: const Icon(Icons.close),
          onPressed: () => context.go('/home'),
        ),
      ),
      body: Column(
        children: [
          // ─── Progress Bar ───
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
            child: Row(
              children: [
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: (_currentStep + 1) / _totalSteps,
                      backgroundColor: AppColors.surfaceContainerHighest,
                      valueColor: const AlwaysStoppedAnimation<Color>(
                        AppColors.tertiary,
                      ),
                      minHeight: 4,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Text(
                  'STEP ${_currentStep + 1}/$_totalSteps',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppColors.onSurfaceVariant,
                    letterSpacing: 0.5,
                  ),
                ),
              ],
            ),
          ),

          // ─── Step Content ───
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 300),
                child: _buildStep(),
              ),
            ),
          ),

          // ─── Navigation Buttons ───
          Padding(
            padding: const EdgeInsets.all(24),
            child: Row(
              children: [
                if (_currentStep > 0)
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _prevStep,
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 16),
                      ),
                      child: const Text('Back'),
                    ),
                  ),
                if (_currentStep > 0) const SizedBox(width: 12),
                Expanded(
                  child: ElevatedButton(
                    onPressed: _isSubmitting
                        ? null
                        : (_currentStep == _totalSteps - 1
                              ? _submitReport
                              : _nextStep),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.secondary,
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                    child: _isSubmitting
                        ? const SizedBox(
                            width: 24,
                            height: 24,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.5,
                              color: Colors.white,
                            ),
                          )
                        : Text(
                            _currentStep == _totalSteps - 1
                                ? 'Submit Report'
                                : 'Next Step',
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStep() {
    switch (_currentStep) {
      case 0:
        return _buildDescriptionStep();
      case 1:
        return _buildCategoryStep();
      case 2:
        return _buildPhotoStep();
      case 3:
        return _buildLocationStep();
      case 4:
        return _buildReviewStep();
      default:
        return const SizedBox.shrink();
    }
  }

  // ─── Step 1: Description ───
  Widget _buildDescriptionStep() {
    return Column(
      key: const ValueKey('desc'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'What did you observe?',
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w600,
            color: AppColors.onSurface,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'Provide a detailed description of the incident. Your safety is our priority; do not put yourself at risk.',
          style: TextStyle(
            fontSize: 14,
            color: AppColors.onSurfaceVariant.withValues(alpha: 0.8),
          ),
        ),
        const SizedBox(height: 24),
        TextFormField(
          controller: _descriptionController,
          maxLines: 8,
          maxLength: AppConstants.maxDescriptionLength,
          style: const TextStyle(color: AppColors.onSurface, fontSize: 16),
          decoration: const InputDecoration(
            hintText:
                'e.g., Suspicious activity at the corner of MG Road, three individuals exchanging packages...',
          ),
        ),
      ],
    );
  }

  // ─── Step 2: Category ───
  Widget _buildCategoryStep() {
    return Column(
      key: const ValueKey('category'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Select Category',
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w600,
            color: AppColors.onSurface,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'Choose the type of incident you are reporting.',
          style: TextStyle(
            fontSize: 14,
            color: AppColors.onSurfaceVariant.withValues(alpha: 0.8),
          ),
        ),
        const SizedBox(height: 24),
        ...AppConstants.categories.map((cat) {
          final isSelected = _selectedCategory == cat;
          final label = AppConstants.categoryLabels[cat] ?? cat;
          final icon = _categoryIcon(cat);

          return Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Material(
              color: isSelected
                  ? AppColors.secondary.withValues(alpha: 0.1)
                  : AppColors.surfaceContainer,
              borderRadius: BorderRadius.circular(12),
              child: InkWell(
                onTap: () => setState(() => _selectedCategory = cat),
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: isSelected
                          ? AppColors.secondary.withValues(alpha: 0.4)
                          : AppColors.outlineVariant.withValues(alpha: 0.3),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        icon,
                        color: isSelected
                            ? AppColors.secondary
                            : AppColors.onSurfaceVariant,
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Text(
                          label,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: isSelected
                                ? FontWeight.w600
                                : FontWeight.w400,
                            color: isSelected
                                ? AppColors.secondary
                                : AppColors.onSurface,
                          ),
                        ),
                      ),
                      if (isSelected)
                        const Icon(
                          Icons.check_circle,
                          color: AppColors.secondary,
                          size: 22,
                        ),
                    ],
                  ),
                ),
              ),
            ),
          );
        }),
        if (_selectedCategory == AppConstants.categoryOther) ...[
          const SizedBox(height: 16),
          TextFormField(
            controller: _otherCategoryDetailController,
            style: const TextStyle(color: AppColors.onSurface),
            decoration: const InputDecoration(
              labelText: 'Please specify category detail *',
              hintText: 'Describe the specific category...',
            ),
          ),
        ],
      ],
    );
  }

  IconData _categoryIcon(String category) {
    switch (category) {
      case 'trafficking':
        return Icons.local_shipping;
      case 'manufacturing':
        return Icons.factory;
      case 'drug_sale':
        return Icons.storefront;
      case 'drug_use':
        return Icons.smoking_rooms;
      case 'possession':
        return Icons.inventory_2;
      default:
        return Icons.report;
    }
  }

  // ─── Step 3: Photos ───
  Widget _buildPhotoStep() {
    return Column(
      key: const ValueKey('photos'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Evidence Upload',
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w600,
            color: AppColors.onSurface,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'Attach photos (optional). Metadata will be stripped for your protection.',
          style: TextStyle(
            fontSize: 14,
            color: AppColors.onSurfaceVariant.withValues(alpha: 0.8),
          ),
        ),
        const SizedBox(height: 16),

        // Photo count
        Text(
          '${_photos.length}/${AppConstants.maxPhotosPerReport} photos',
          style: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: AppColors.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 12),

        // Add photo buttons
        Row(
          children: [
            Expanded(
              child: _PhotoActionButton(
                icon: Icons.add_a_photo,
                label: 'Camera',
                onTap: () => _pickPhoto(ImageSource.camera),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _PhotoActionButton(
                icon: Icons.photo_library,
                label: 'Gallery',
                onTap: () => _pickPhoto(ImageSource.gallery),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),

        // Photo previews
        if (_photos.isNotEmpty)
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: _photos.asMap().entries.map((entry) {
              return Stack(
                children: [
                  Container(
                    width: 80,
                    height: 80,
                    decoration: BoxDecoration(
                      color: AppColors.surfaceContainer,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppColors.outlineVariant),
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(11),
                      child: kIsWeb
                          ? Image.network(entry.value.path, fit: BoxFit.cover)
                          : Image.file(
                              File(entry.value.path),
                              fit: BoxFit.cover,
                            ),
                    ),
                  ),
                  Positioned(
                    top: -4,
                    right: -4,
                    child: GestureDetector(
                      onTap: () => _removePhoto(entry.key),
                      child: Container(
                        width: 24,
                        height: 24,
                        decoration: const BoxDecoration(
                          shape: BoxShape.circle,
                          color: AppColors.error,
                        ),
                        child: const Icon(
                          Icons.close,
                          size: 14,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                ],
              );
            }).toList(),
          ),

        const SizedBox(height: 16),

        // Security note
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: AppColors.surfaceContainerLow,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            children: [
              const Icon(Icons.security, color: AppColors.secondary, size: 18),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'All uploads are encrypted and metadata-stripped.',
                  style: TextStyle(
                    fontSize: 12,
                    color: AppColors.onSurfaceVariant.withValues(alpha: 0.7),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // ─── Step 4: Location ───
  Widget _buildLocationStep() {
    final currentDistrictVal = KeralaLocations.districts.contains(_districtController.text)
        ? _districtController.text
        : null;

    return Column(
      key: const ValueKey('location'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Location Details',
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w600,
            color: AppColors.onSurface,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'Enter the location details where the incident occurred. Tap "Fetch Location" to auto-detect or type manually.',
          style: TextStyle(
            fontSize: 14,
            color: AppColors.onSurfaceVariant.withValues(alpha: 0.8),
          ),
        ),
        const SizedBox(height: 20),

        // Fetch Location Button with Inline Loading
        Column(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            SizedBox(
              width: double.infinity,
              height: 54,
              child: OutlinedButton.icon(
                onPressed: _isFetchingLocation ? null : _getCurrentLocation,
                icon: _isFetchingLocation
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          valueColor: AlwaysStoppedAnimation(
                            AppColors.tertiary,
                          ),
                        ),
                      )
                    : const Icon(Icons.my_location, color: AppColors.tertiary),
                label: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _isFetchingLocation
                          ? 'Fetching location...'
                          : 'Fetch Current Location',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    if (_isFetchingLocation) ...[
                      const SizedBox(width: 8),
                      const Text(
                        '(GPS active)',
                        style: TextStyle(
                          fontSize: 12,
                          fontStyle: FontStyle.italic,
                        ),
                      ),
                    ],
                  ],
                ),
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.all(16),
                  side: const BorderSide(color: AppColors.tertiary, width: 1.5),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 6),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  Icons.info_outline,
                  size: 13,
                  color: AppColors.tertiary.withValues(alpha: 0.9),
                ),
                const SizedBox(width: 4),
                Text(
                  'Tap button to auto-fill GPS & area, or enter details manually below.',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppColors.tertiary.withValues(alpha: 0.9),
                  ),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 20),

        // M3 Location Card containing all fields
        Card(
          elevation: 1,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: const BorderSide(color: AppColors.outlineVariant, width: 1),
          ),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(Icons.pin_drop_outlined, color: AppColors.primary, size: 20),
                    SizedBox(width: 8),
                    Text(
                      'Incident Location Details',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: AppColors.primary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),

                // State * (Mandatory)
                TextFormField(
                  controller: _stateController,
                  style: const TextStyle(color: AppColors.onSurface),
                  decoration: const InputDecoration(
                    labelText: 'State *',
                    prefixIcon: Icon(
                      Icons.map_outlined,
                      color: AppColors.onSurfaceVariant,
                      size: 20,
                    ),
                  ),
                ),
                const SizedBox(height: 14),

                // District * (Mandatory - Select or Manual)
                DropdownButtonFormField<String>(
                  initialValue: currentDistrictVal,
                  dropdownColor: Colors.white,
                  style: const TextStyle(color: AppColors.onSurface, fontSize: 14),
                  decoration: const InputDecoration(
                    labelText: 'District *',
                    prefixIcon: Icon(
                      Icons.near_me_outlined,
                      color: AppColors.onSurfaceVariant,
                      size: 20,
                    ),
                  ),
                  items: KeralaLocations.districts.map((d) {
                    return DropdownMenuItem<String>(
                      value: d,
                      child: Text(d, style: const TextStyle(color: Colors.black)),
                    );
                  }).toList(),
                  onChanged: (val) {
                    if (val != null) {
                      setState(() {
                        _districtController.text = val;
                      });
                    }
                  },
                ),
                const SizedBox(height: 14),

                // Area / Locality * (Mandatory)
                TextFormField(
                  controller: _villageController,
                  style: const TextStyle(color: AppColors.onSurface),
                  decoration: const InputDecoration(
                    labelText: 'Area / Locality *',
                    prefixIcon: Icon(
                      Icons.location_city_outlined,
                      color: AppColors.onSurfaceVariant,
                      size: 20,
                    ),
                    hintText: 'e.g. Kakkanad, Kaloor, Mg Road...',
                  ),
                ),
                const SizedBox(height: 14),

                // Landmark * (Mandatory)
                TextFormField(
                  controller: _landmarkController,
                  style: const TextStyle(color: AppColors.onSurface),
                  decoration: const InputDecoration(
                    labelText: 'Landmark *',
                    prefixIcon: Icon(
                      Icons.assistant_navigation,
                      color: AppColors.onSurfaceVariant,
                      size: 20,
                    ),
                    hintText: 'Near school, opposite temple, bus stand...',
                  ),
                ),
                const SizedBox(height: 14),

                // Address Details (Optional)
                TextFormField(
                  controller: _addressController,
                  maxLines: 2,
                  style: const TextStyle(color: AppColors.onSurface),
                  decoration: const InputDecoration(
                    labelText: 'Address Details (optional)',
                    prefixIcon: Icon(
                      Icons.home_outlined,
                      color: AppColors.onSurfaceVariant,
                      size: 20,
                    ),
                    hintText: 'House name, street, building number...',
                  ),
                ),
                const SizedBox(height: 16),

                const Divider(),
                const SizedBox(height: 12),

                // GPS Coordinates (Optional - Auto-filled by GPS)
                const Text(
                  'GPS Coordinates (Optional — Auto-filled via Fetch Location)',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppColors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _latitudeController,
                        readOnly: true,
                        style: const TextStyle(color: AppColors.onSurface, fontSize: 12),
                        decoration: const InputDecoration(
                          labelText: 'Latitude (Optional)',
                          prefixIcon: Icon(
                            Icons.my_location,
                            color: AppColors.onSurfaceVariant,
                            size: 18,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextFormField(
                        controller: _longitudeController,
                        readOnly: true,
                        style: const TextStyle(color: AppColors.onSurface, fontSize: 12),
                        decoration: const InputDecoration(
                          labelText: 'Longitude (Optional)',
                          prefixIcon: Icon(
                            Icons.my_location,
                            color: AppColors.onSurfaceVariant,
                            size: 18,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  // ─── Step 5: Review ───
  Widget _buildReviewStep() {
    return Column(
      key: const ValueKey('review'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Final Review',
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w600,
            color: AppColors.onSurface,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'Review your report before submission. Once sent, it cannot be edited.',
          style: TextStyle(
            fontSize: 14,
            color: AppColors.onSurfaceVariant.withValues(alpha: 0.8),
          ),
        ),
        const SizedBox(height: 24),

        _ReviewCard(
          label: 'DESCRIPTION',
          content: _descriptionController.text.trim(),
        ),
        const SizedBox(height: 12),
        _ReviewCard(
          label: 'CATEGORY',
          content: AppConstants.categoryLabels[_selectedCategory] ?? '—',
        ),
        const SizedBox(height: 12),
        _ReviewCard(
          label: 'PHOTOS',
          content: _photos.isEmpty
              ? 'No photos attached'
              : '${_photos.length} photo(s) attached',
        ),
        if (_photos.isNotEmpty) ...[
          const SizedBox(height: 8),
          SizedBox(
            height: 80,
            child: ListView.builder(
              scrollDirection: Axis.horizontal,
              itemCount: _photos.length,
              itemBuilder: (context, index) {
                final photo = _photos[index];
                return Container(
                  margin: const EdgeInsets.only(right: 8),
                  width: 80,
                  height: 80,
                  decoration: BoxDecoration(
                    color: AppColors.surfaceContainer,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppColors.outlineVariant),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(11),
                    child: kIsWeb
                        ? Image.network(photo.path, fit: BoxFit.cover)
                        : Image.file(File(photo.path), fit: BoxFit.cover),
                  ),
                );
              },
            ),
          ),
        ],
        const SizedBox(height: 12),
        _ReviewCard(
          label: 'LOCATION',
          content: [
            _stateController.text.trim(),
            _districtController.text.trim(),
            _talukController.text.trim(),
            _villageController.text.trim(),
            _wardController.text.trim().isNotEmpty
                ? 'Ward ${_wardController.text.trim()}'
                : '',
            _addressController.text.trim(),
            _pincodeController.text.trim(),
          ].where((s) => s.isNotEmpty).join(', '),
        ),
      ],
    );
  }

  // ─── Success Screen ───
  Widget _buildSuccessScreen() {
    return Scaffold(
      backgroundColor: AppColors.surface,
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 80,
                height: 80,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.green.withValues(alpha: 0.15),
                ),
                child: const Icon(
                  Icons.check_circle,
                  color: Colors.green,
                  size: 48,
                ),
              ),
              const SizedBox(height: 24),
              const Text(
                'Report Submitted',
                style: TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w700,
                  color: AppColors.onSurface,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Your report has been submitted anonymously.',
                style: TextStyle(
                  fontSize: 14,
                  color: AppColors.onSurfaceVariant.withValues(alpha: 0.8),
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 24),
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: AppColors.surfaceContainer,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Column(
                  children: [
                    const Text(
                      'TRACKING ID',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppColors.onSurfaceVariant,
                        letterSpacing: 1,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      _submittedReportId!,
                      style: const TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w800,
                        color: AppColors.tertiary,
                        letterSpacing: 2,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Save this ID to track your report status',
                      style: TextStyle(
                        fontSize: 12,
                        color: AppColors.onSurfaceVariant.withValues(
                          alpha: 0.6,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 32),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: () => context.go('/track/${_submittedReportId!}'),
                  child: const Text('Track Report'),
                ),
              ),
              const SizedBox(height: 12),
              TextButton(
                onPressed: () => context.go('/home'),
                child: const Text('Back to Home'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PhotoActionButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _PhotoActionButton({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.surfaceContainer,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 24),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: AppColors.outlineVariant,
              style: BorderStyle.solid,
            ),
          ),
          child: Column(
            children: [
              Icon(icon, color: AppColors.tertiary, size: 28),
              const SizedBox(height: 8),
              Text(
                label,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: AppColors.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ReviewCard extends StatelessWidget {
  final String label;
  final String content;

  const _ReviewCard({required this.label, required this.content});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surfaceContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: AppColors.secondary,
              letterSpacing: 0.5,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            content.isEmpty ? '—' : content,
            style: TextStyle(
              fontSize: 14,
              color: AppColors.onSurface.withValues(alpha: 0.8),
            ),
          ),
        ],
      ),
    );
  }
}
