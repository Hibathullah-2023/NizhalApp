import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:geolocator/geolocator.dart';
import 'package:geocoding/geocoding.dart';

import '../../constants/app_colors.dart';
import '../../constants/kerala_locations.dart';
import '../../core/network/websocket_service.dart';
import '../../core/network/connection_monitor.dart';
import '../../services/auth_service.dart';

import '../../features/ai_chat/ai_engine_manager.dart';
import '../../features/ai_chat/data/datasources/ai_websocket_datasource.dart';
import '../../features/ai_chat/data/datasources/ai_gemini_datasource.dart';
import '../../features/ai_chat/data/datasources/ai_firestore_datasource.dart';
import '../../features/ai_chat/data/repositories/ai_repository_impl.dart';
import '../../features/ai_chat/domain/usecases/send_chat_message_usecase.dart';
import '../../features/ai_chat/domain/usecases/get_chat_history_usecase.dart';
import '../../features/ai_chat/presentation/bloc/ai_chat_bloc.dart';
import '../../features/ai_chat/presentation/bloc/ai_chat_event.dart';
import '../../features/ai_chat/presentation/bloc/ai_chat_state.dart';
import '../../features/ai_chat/presentation/widgets/chat_bubble_widget.dart';

/// Combined Rehabilitation screen featuring the AI Chatbot and Nearby Centres Directory.
class RehabChatScreen extends StatefulWidget {
  const RehabChatScreen({super.key});

  @override
  State<RehabChatScreen> createState() => _RehabChatScreenState();
}

class _RehabChatScreenState extends State<RehabChatScreen> {
  String? _detectedDistrict;
  String? _selectedDistrict;

  late final WebSocketService _wsService;
  late final ConnectionMonitor _connMonitor;
  late final AIEngineManager _engineManager;
  late final AIChatBloc _chatBloc;

  final TextEditingController _messageController = TextEditingController();
  final ScrollController _scrollController = ScrollController();

  final List<Map<String, String>> _centres = [
    {
      'name': 'Government De-Addiction Centre, TVM',
      'district': 'Thiruvananthapuram',
      'city': 'Thiruvananthapuram',
      'address': 'General Hospital Campus, Thiruvananthapuram',
      'phone': '+914712307874',
    },
    {
      'name': 'Government De-addiction Centre, Ernakulam',
      'district': 'Ernakulam',
      'city': 'Kochi',
      'address': 'General Hospital, Ernakulam',
      'phone': '+914842361251',
    },
    {
      'name': 'Government De-addiction Centre, Kozhikode',
      'district': 'Kozhikode',
      'city': 'Kozhikode',
      'address': 'Mental Health Centre Campus, Kuthiravattom, Kozhikode',
      'phone': '+914952741385',
    },
    {
      'name': 'Government De-Addiction Centre, Thrissur',
      'district': 'Thrissur',
      'city': 'Thrissur',
      'address': 'District Hospital, Thrissur',
      'phone': '+914872333060',
    },
    {
      'name': 'Government De-Addiction Centre, Kollam',
      'district': 'Kollam',
      'city': 'Kollam',
      'address': 'District Hospital, Kollam',
      'phone': '+914742795017',
    },
    {
      'name': 'Government De-Addiction Centre, Palakkad',
      'district': 'Palakkad',
      'city': 'Palakkad',
      'address': 'District Hospital, Palakkad',
      'phone': '+914912534430',
    },
    {
      'name': 'Government De-Addiction Centre, Kannur',
      'district': 'Kannur',
      'city': 'Kannur',
      'address': 'District Hospital, Kannur',
      'phone': '+914972734342',
    },
    {
      'name': 'Punarnava De-Addiction Centre',
      'district': 'Kottayam',
      'city': 'Kottayam',
      'address': 'Medical College Road, Kottayam',
      'phone': '+914812563612',
    },
  ];

  @override
  void initState() {
    super.initState();
    _detectCurrentDistrict();
    _setupArchitecture();
  }

  void _setupArchitecture() {
    _wsService = WebSocketService();
    _connMonitor = ConnectionMonitor();
    _engineManager = AIEngineManager(
      webSocketService: _wsService,
      connectionMonitor: _connMonitor,
    );

    final repository = AIRepositoryImpl(
      webSocketDataSource: AIWebSocketDataSource(_wsService),
      geminiDataSource: AIGeminiDataSource(),
      firestoreDataSource: AIFirestoreDataSource(),
    );

    _chatBloc = AIChatBloc(
      engineManager: _engineManager,
      sendChatMessageUseCase: SendChatMessageUseCase(repository),
      getChatHistoryUseCase: GetChatHistoryUseCase(repository),
    );

    _engineManager.eventStream.listen((eventMsg) {
      if (mounted) {
        ScaffoldMessenger.of(context).hideCurrentSnackBar();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              eventMsg,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            duration: const Duration(seconds: 4),
            behavior: SnackBarBehavior.floating,
            backgroundColor:
                eventMsg.contains('Connected to RAG') ||
                    eventMsg.contains('Reconnected to RAG')
                ? Colors.green[800]
                : Colors.amber[900],
          ),
        );
      }
    });

    final authService = context.read<AuthService>();
    final userUid = authService.currentUser?.uid ?? 'anonymous_user';
    _chatBloc.add(InitializeAIChatEvent(userUid));
  }

  Future<void> _detectCurrentDistrict() async {
    try {
      LocationPermission permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.whileInUse ||
          permission == LocationPermission.always) {
        final position =
            await Geolocator.getLastKnownPosition() ??
            await Geolocator.getCurrentPosition(
              locationSettings: const LocationSettings(
                accuracy: LocationAccuracy.low,
                timeLimit: Duration(seconds: 10),
              ),
            );
        List<Placemark> placemarks = [];
        try {
          placemarks = await placemarkFromCoordinates(
            position.latitude,
            position.longitude,
          );
        } catch (_) {}

        if (placemarks.isNotEmpty) {
          final pm = placemarks.first;
          final cleanSubAdmin = (pm.subAdministrativeArea ?? '').toLowerCase();
          final cleanLocality = (pm.locality ?? '').toLowerCase();

          for (final district in KeralaLocations.districts) {
            if (cleanSubAdmin.contains(district.toLowerCase()) ||
                cleanLocality.contains(district.toLowerCase()) ||
                (pm.administrativeArea ?? '').toLowerCase().contains(
                  district.toLowerCase(),
                )) {
              if (mounted) {
                setState(() {
                  _detectedDistrict = district;
                  _selectedDistrict = district;
                });
              }
              break;
            }
          }
        }
      }
    } catch (_) {}
  }

  void _sendMessage() {
    final text = _messageController.text.trim();
    if (text.isEmpty) return;

    _messageController.clear();
    _chatBloc.add(
      SendMessageEvent(
        message: text,
        district: _selectedDistrict ?? _detectedDistrict,
      ),
    );
    _scrollToBottom();
  }

  void _scrollToBottom() {
    Future.delayed(const Duration(milliseconds: 100), () {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _makeCall(String phone) async {
    final Uri url = Uri(scheme: 'tel', path: phone);
    if (await canLaunchUrl(url)) {
      await launchUrl(url);
    }
  }

  @override
  void dispose() {
    _messageController.dispose();
    _scrollController.dispose();
    _chatBloc.close();
    _connMonitor.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final authService = context.read<AuthService>();

    return BlocProvider<AIChatBloc>.value(
      value: _chatBloc,
      child: DefaultTabController(
        length: 2,
        child: Scaffold(
          backgroundColor: AppColors.surface,
          appBar: AppBar(
            title: const Text('Rehabilitation Support'),
            actions: [
              IconButton(
                icon: const Icon(
                  Icons.logout,
                  color: AppColors.onSurfaceVariant,
                ),
                onPressed: () async {
                  await authService.logout();
                  if (context.mounted) {
                    context.go('/login');
                  }
                },
              ),
            ],
            bottom: const TabBar(
              indicatorColor: AppColors.secondary,
              labelColor: AppColors.secondary,
              unselectedLabelColor: AppColors.onSurfaceVariant,
              tabs: [
                Tab(icon: Icon(Icons.psychology), text: 'AI Chatbot'),
                Tab(icon: Icon(Icons.local_hospital), text: 'Nearby Centres'),
              ],
            ),
          ),
          body: TabBarView(
            children: [
              // ─── Tab 1: Dual-Mode AI Chatbot ───
              BlocBuilder<AIChatBloc, AIChatState>(
                builder: (context, state) {
                  return Column(
                    children: [
                      // Disclaimer banner
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 8,
                        ),
                        color: AppColors.surfaceContainerLow,
                        child: Row(
                          children: [
                            const Icon(
                              Icons.info_outline,
                              color: AppColors.onSurfaceVariant,
                              size: 14,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'This assistant provides supportive info, not medical diagnosis or professional therapy.',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: AppColors.onSurfaceVariant.withValues(
                                    alpha: 0.8,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),

                      // Chat Messages List
                      Expanded(
                        child: ListView.builder(
                          controller: _scrollController,
                          padding: const EdgeInsets.all(16),
                          itemCount:
                              state.messages.length + (state.isTyping ? 1 : 0),
                          itemBuilder: (context, index) {
                            if (state.isTyping &&
                                index == state.messages.length) {
                              return Align(
                                alignment: Alignment.centerLeft,
                                child: Container(
                                  margin: const EdgeInsets.only(bottom: 12),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 16,
                                    vertical: 12,
                                  ),
                                  decoration: BoxDecoration(
                                    color: AppColors.surfaceContainerHigh,
                                    borderRadius: const BorderRadius.only(
                                      topLeft: Radius.circular(16),
                                      topRight: Radius.circular(16),
                                      bottomLeft: Radius.circular(4),
                                      bottomRight: Radius.circular(16),
                                    ),
                                    border: Border.all(
                                      color: AppColors.divider,
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      SizedBox(
                                        width: 16,
                                        height: 16,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          color: AppColors.secondary.withValues(
                                            alpha: 0.6,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                      Text(
                                        'AI is thinking...',
                                        style: TextStyle(
                                          fontSize: 13,
                                          color: AppColors.onSurfaceVariant
                                              .withValues(alpha: 0.7),
                                          fontStyle: FontStyle.italic,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            }

                            final msg = state.messages[index];
                            return ChatBubbleWidget(message: msg);
                          },
                        ),
                      ),

                      // Chat Input Field
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: const BoxDecoration(
                          color: AppColors.surfaceContainerLowest,
                          border: Border(
                            top: BorderSide(color: AppColors.divider),
                          ),
                        ),
                        child: SafeArea(
                          child: Row(
                            children: [
                              Expanded(
                                child: TextFormField(
                                  controller: _messageController,
                                  style: const TextStyle(
                                    color: AppColors.onSurface,
                                  ),
                                  decoration: InputDecoration(
                                    hintText:
                                        'Ask about recovery, rehab, coping...',
                                    contentPadding: const EdgeInsets.symmetric(
                                      horizontal: 16,
                                      vertical: 12,
                                    ),
                                    fillColor: AppColors.surfaceContainer,
                                    filled: true,
                                    border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(24),
                                      borderSide: BorderSide.none,
                                    ),
                                  ),
                                  onFieldSubmitted: (_) => _sendMessage(),
                                ),
                              ),
                              const SizedBox(width: 8),
                              GestureDetector(
                                onTap: _sendMessage,
                                child: Container(
                                  padding: const EdgeInsets.all(12),
                                  decoration: const BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: AppColors.secondary,
                                  ),
                                  child: const Icon(
                                    Icons.send,
                                    color: AppColors.onSecondary,
                                    size: 20,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),

              // ─── Tab 2: Nearby Centres ───
              Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: DropdownButtonFormField<String>(
                      initialValue: _selectedDistrict,
                      dropdownColor: AppColors.surfaceContainerHigh,
                      decoration: const InputDecoration(
                        labelText: 'Filter by District',
                        prefixIcon: Icon(Icons.map_outlined),
                      ),
                      items: [
                        const DropdownMenuItem<String>(
                          value: null,
                          child: Text('All Districts'),
                        ),
                        ...KeralaLocations.districts.map((d) {
                          return DropdownMenuItem<String>(
                            value: d,
                            child: Text(d),
                          );
                        }),
                      ],
                      onChanged: (val) {
                        setState(() {
                          _selectedDistrict = val;
                        });
                      },
                    ),
                  ),
                  Expanded(
                    child: () {
                      final List<Map<String, String>> sortedCentres =
                          List<Map<String, String>>.from(_centres)
                            ..sort((a, b) {
                              if (_detectedDistrict != null) {
                                final matchA =
                                    a['district'] == _detectedDistrict ? 0 : 1;
                                final matchB =
                                    b['district'] == _detectedDistrict ? 0 : 1;
                                return matchA.compareTo(matchB);
                              }
                              return 0;
                            });

                      final filteredCentres = _selectedDistrict == null
                          ? sortedCentres
                          : sortedCentres
                                .where(
                                  (c) => c['district'] == _selectedDistrict,
                                )
                                .toList();

                      if (filteredCentres.isEmpty) {
                        return Center(
                          child: Text(
                            'No centres found in this district.',
                            style: TextStyle(
                              color: AppColors.onSurfaceVariant.withValues(
                                alpha: 0.6,
                              ),
                            ),
                          ),
                        );
                      }

                      return ListView.separated(
                        padding: const EdgeInsets.all(16),
                        itemCount: filteredCentres.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 12),
                        itemBuilder: (context, index) {
                          final centre = filteredCentres[index];
                          return Container(
                            padding: const EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              color: AppColors.surfaceContainerHigh,
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(color: AppColors.divider),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  centre['name']!,
                                  style: const TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.bold,
                                    color: AppColors.onSurface,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  'District: ${centre['district']!} • ${centre['city']!}',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: AppColors.secondary,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  centre['address']!,
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: AppColors.onSurfaceVariant
                                        .withValues(alpha: 0.8),
                                  ),
                                ),
                                const SizedBox(height: 12),
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.end,
                                  children: [
                                    OutlinedButton.icon(
                                      onPressed: () =>
                                          _makeCall(centre['phone']!),
                                      icon: const Icon(Icons.phone, size: 16),
                                      label: const Text('Call Centre'),
                                      style: OutlinedButton.styleFrom(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 16,
                                          vertical: 8,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          );
                        },
                      );
                    }(),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
