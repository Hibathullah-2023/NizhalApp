import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../constants/app_colors.dart';

/// User Assistance / Help Center & FAQ Screen
class FaqScreen extends StatefulWidget {
  const FaqScreen({super.key});

  @override
  State<FaqScreen> createState() => _FaqScreenState();
}

class _FaqScreenState extends State<FaqScreen> {
  final TextEditingController _searchController = TextEditingController();
  String _selectedCategory = 'all';
  String _searchQuery = '';
  String _supportPhone = '+919447380000'; // fallback
  String _supportEmail = 'support@nizhal.kerala.gov.in'; // fallback

  final List<String> _categories = [
    'all',
    'general',
    'anonymity',
    'safety',
    'legal',
    'rehab',
  ];

  static final List<Map<String, dynamic>> _dummyFaqs = [
    {
      'question': 'How is my identity protected when I file a report?',
      'answer': 'Your identity is encrypted using multi-tier SHA hashing and stored separately from report details. You are assigned a masked anonymous ID (e.g. NX-8821).',
      'category': 'anonymity',
      'order': 1,
      'isActive': true,
    },
    {
      'question': 'What emergency helpline should I contact for immediate intervention?',
      'answer': 'Contact Kerala Narcotics Helpline at +919447380000 or email support@nizhal.kerala.gov.in for immediate response.',
      'category': 'general',
      'order': 2,
      'isActive': true,
    },
    {
      'question': 'Can I track the progress of my submitted report?',
      'answer': 'Yes, use your unique Track ID on the Track Report screen to view real-time investigation timeline updates.',
      'category': 'safety',
      'order': 3,
      'isActive': true,
    },
    {
      'question': 'What legal protections apply to whistleblowers?',
      'answer': 'Informants are protected under NDPS guidelines and state whistleblower protection provisions guaranteeing total confidentiality.',
      'category': 'legal',
      'order': 4,
      'isActive': true,
    },
    {
      'question': 'How do I locate nearest de-addiction and rehabilitation centres?',
      'answer': 'Access the Rehab Centres tab to browse verified government and NGO rehabilitation facilities across Kerala.',
      'category': 'rehab',
      'order': 5,
      'isActive': true,
    },
  ];

  @override
  void initState() {
    super.initState();
    _loadSupportConfig();
  }

  Future<void> _loadSupportConfig() async {
    try {
      final doc = await FirebaseFirestore.instance
          .collection('config')
          .doc('support')
          .get();
      if (doc.exists && mounted) {
        final data = doc.data();
        if (data != null) {
          setState(() {
            _supportPhone = data['phone'] ?? _supportPhone;
            _supportEmail = data['email'] ?? _supportEmail;
          });
        }
      }
    } catch (e) {
      debugPrint('Error loading support config: $e');
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _contactSupport() async {
    showModalBottomSheet(
      context: context,
      backgroundColor: AppColors.surfaceContainerHigh,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(20.0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Contact Support Helpdesk',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Choose a channel to connect with our emergency or support teams.',
                  style: TextStyle(
                    fontSize: 14,
                    color: AppColors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 20),
                ListTile(
                  leading: const Icon(Icons.phone_in_talk, color: AppColors.error),
                  title: const Text('Call Support Helpline', style: TextStyle(color: Colors.white)),
                  subtitle: Text(_supportPhone, style: const TextStyle(color: AppColors.onSurfaceVariant)),
                  onTap: () async {
                    Navigator.pop(context);
                    final Uri telUri = Uri(scheme: 'tel', path: _supportPhone);
                    try {
                      await launchUrl(telUri, mode: LaunchMode.externalApplication);
                    } catch (e) {
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text('Could not open phone dialer: $e')),
                        );
                      }
                    }
                  },
                ),
                const Divider(color: AppColors.divider),
                ListTile(
                  leading: const Icon(Icons.email, color: AppColors.secondary),
                  title: const Text('Email Support', style: TextStyle(color: Colors.white)),
                  subtitle: Text(_supportEmail, style: const TextStyle(color: AppColors.onSurfaceVariant)),
                  onTap: () async {
                    Navigator.pop(context);
                    final Uri mailUri = Uri(
                      scheme: 'mailto',
                      path: _supportEmail,
                      queryParameters: {'subject': 'Nizhal App Support Inquiry'},
                    );
                    try {
                      await launchUrl(mailUri, mode: LaunchMode.externalApplication);
                    } catch (e) {
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text('Could not open email app: $e')),
                        );
                      }
                    }
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Help Center & FAQ'),
        elevation: 0,
        backgroundColor: AppColors.surface,
        foregroundColor: AppColors.onSurface,
      ),
      body: Column(
        children: [
          // ─── Header & Search Search Bar ───
          Container(
            color: AppColors.surface,
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'How can we help you?',
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                    color: AppColors.onSurface,
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _searchController,
                  style: const TextStyle(color: AppColors.onSurface),
                  onChanged: (val) {
                    setState(() {
                      _searchQuery = val.trim().toLowerCase();
                    });
                  },
                  decoration: InputDecoration(
                    hintText: 'Search questions, keywords...',
                    prefixIcon: const Icon(
                      Icons.search,
                      color: AppColors.onSurfaceVariant,
                    ),
                    suffixIcon: _searchQuery.isNotEmpty
                        ? IconButton(
                            icon: const Icon(
                              Icons.clear,
                              color: AppColors.onSurfaceVariant,
                            ),
                            onPressed: () {
                              _searchController.clear();
                              setState(() {
                                _searchQuery = '';
                              });
                            },
                          )
                        : null,
                    filled: true,
                    fillColor: AppColors.surfaceContainerLow,
                    contentPadding: const EdgeInsets.symmetric(vertical: 0),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: const BorderSide(color: AppColors.divider),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: const BorderSide(color: AppColors.divider),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: const BorderSide(
                        color: AppColors.secondary,
                        width: 1.5,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),

          // ─── Category Filter Chips ───
          Container(
            height: 48,
            color: AppColors.surface,
            padding: const EdgeInsets.only(bottom: 8),
            child: ListView.builder(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              itemCount: _categories.length,
              itemBuilder: (context, index) {
                final cat = _categories[index];
                final isSelected = _selectedCategory == cat;
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: FilterChip(
                    label: Text(
                      cat[0].toUpperCase() + cat.substring(1),
                      style: TextStyle(
                        color: isSelected
                            ? AppColors.onSecondary
                            : AppColors.onSurfaceVariant,
                        fontWeight: isSelected
                            ? FontWeight.bold
                            : FontWeight.normal,
                      ),
                    ),
                    selected: isSelected,
                    selectedColor: AppColors.secondary,
                    checkmarkColor: AppColors.onSecondary,
                    backgroundColor: AppColors.surfaceContainer,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(20),
                    ),
                    onSelected: (selected) {
                      setState(() {
                        _selectedCategory = cat;
                      });
                    },
                  ),
                );
              },
            ),
          ),
          const Divider(height: 1, color: AppColors.divider),

          // ─── FAQ List Stream ───
          Expanded(
            child: StreamBuilder<QuerySnapshot>(
              stream: FirebaseFirestore.instance
                  .collection('faqs')
                  .orderBy('order')
                  .snapshots(),
              builder: (context, snapshot) {
                List<Map<String, dynamic>> faqItems = [];

                if (snapshot.hasData && snapshot.data!.docs.isNotEmpty) {
                  faqItems = snapshot.data!.docs.map((doc) {
                    final data = doc.data() as Map<String, dynamic>;
                    return {
                      'id': doc.id,
                      'question': data['question'] ?? '',
                      'answer': data['answer'] ?? '',
                      'category': data['category'] ?? 'general',
                      'isActive': data['isActive'] ?? true,
                      'order': data['order'] ?? 1,
                    };
                  }).toList();
                } else {
                  // Fallback to static dummy FAQs when offline, unauthenticated, or on permission error
                  faqItems = _dummyFaqs;
                }

                // Client-side filtering for offline resilience & search query matching
                final filteredFaqs = faqItems.where((data) {
                  final isActive = data['isActive'] as bool? ?? true;
                  if (!isActive) return false;

                  final question = (data['question'] as String? ?? '').toLowerCase();
                  final answer = (data['answer'] as String? ?? '').toLowerCase();
                  final category = (data['category'] as String? ?? 'general').toLowerCase();

                  final matchesCategory =
                      _selectedCategory == 'all' || category == _selectedCategory;
                  final matchesSearch =
                      _searchQuery.isEmpty ||
                      question.contains(_searchQuery) ||
                      answer.contains(_searchQuery);

                  return matchesCategory && matchesSearch;
                }).toList();

                if (filteredFaqs.isEmpty) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24.0),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.help_outline,
                            size: 64,
                            color: AppColors.onSurfaceVariant.withValues(
                              alpha: 0.5,
                            ),
                          ),
                          const SizedBox(height: 16),
                          const Text(
                            'No FAQs found',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              color: AppColors.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 8),
                          const Text(
                            'Try adjusting your search filters or check your connection.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 14,
                              color: AppColors.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }

                return ListView.builder(
                  padding: const EdgeInsets.all(16),
                  itemCount: filteredFaqs.length,
                  itemBuilder: (context, index) {
                    final data = filteredFaqs[index];
                    return _FaqCard(
                      question: data['question'] ?? '',
                      answer: data['answer'] ?? '',
                      category: data['category'] ?? 'general',
                    );
                  },
                );
              },
            ),
          ),

          // ─── Contact Support Footer ───
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AppColors.surface,
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.05),
                  blurRadius: 10,
                  offset: const Offset(0, -4),
                ),
              ],
            ),
            child: SafeArea(
              child: SizedBox(
                width: double.infinity,
                height: 56,
                child: ElevatedButton.icon(
                  onPressed: _contactSupport,
                  icon: const Icon(Icons.phone_in_talk, color: Colors.white),
                  label: const Text(
                    'Contact Support Helpline',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                    ),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.error,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _FaqCard extends StatefulWidget {
  final String question;
  final String answer;
  final String category;

  const _FaqCard({
    required this.question,
    required this.answer,
    required this.category,
  });

  @override
  State<_FaqCard> createState() => _FaqCardState();
}

class _FaqCardState extends State<_FaqCard> {
  bool _isExpanded = false;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.divider),
      ),
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          title: Text(
            widget.question,
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: AppColors.onSurface,
            ),
          ),
          leading: Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: AppColors.secondary.withValues(alpha: 0.1),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.question_answer_outlined,
              color: AppColors.secondary,
              size: 18,
            ),
          ),
          trailing: AnimatedRotation(
            turns: _isExpanded ? 0.5 : 0,
            duration: const Duration(milliseconds: 200),
            child: const Icon(
              Icons.expand_more,
              color: AppColors.onSurfaceVariant,
            ),
          ),
          onExpansionChanged: (expanded) {
            setState(() {
              _isExpanded = expanded;
            });
          },
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Divider(color: AppColors.divider),
                  const SizedBox(height: 8),
                  Text(
                    widget.answer,
                    style: const TextStyle(
                      fontSize: 14,
                      color: AppColors.onSurfaceVariant,
                      height: 1.5,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerRight,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.surfaceContainer,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        widget.category.toUpperCase(),
                        style: const TextStyle(
                          fontSize: 9,
                          fontWeight: FontWeight.bold,
                          color: AppColors.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
