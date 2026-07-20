import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../../constants/app_colors.dart';

/// Admin FAQ Management CRUD Screen
class AdminManageFaqsScreen extends StatefulWidget {
  const AdminManageFaqsScreen({super.key});

  @override
  State<AdminManageFaqsScreen> createState() => _AdminManageFaqsScreenState();
}

class _AdminManageFaqsScreenState extends State<AdminManageFaqsScreen> {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  void _showFaqFormDialog({String? faqId, Map<String, dynamic>? faqData}) {
    final formKey = GlobalKey<FormState>();
    final questionController = TextEditingController(
      text: faqData?['question'] ?? '',
    );
    final answerController = TextEditingController(
      text: faqData?['answer'] ?? '',
    );
    final orderController = TextEditingController(
      text: faqData != null ? '${faqData['order']}' : '1',
    );
    String selectedCategory = faqData?['category'] ?? 'general';
    bool isActive = faqData?['isActive'] ?? true;

    final categories = ['general', 'anonymity', 'safety', 'legal', 'rehab'];

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              backgroundColor: AppColors.surfaceContainerHigh,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              title: Text(faqId == null ? 'Add New FAQ' : 'Edit FAQ'),
              content: SizedBox(
                width: 400,
                child: Form(
                  key: formKey,
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // Question field
                        TextFormField(
                          controller: questionController,
                          style: const TextStyle(color: AppColors.onSurface),
                          maxLines: 2,
                          decoration: const InputDecoration(
                            labelText: 'Question *',
                            alignLabelWithHint: true,
                          ),
                          validator: (val) => val == null || val.trim().isEmpty
                              ? 'Question required'
                              : null,
                        ),
                        const SizedBox(height: 16),

                        // Answer field
                        TextFormField(
                          controller: answerController,
                          style: const TextStyle(color: AppColors.onSurface),
                          maxLines: 4,
                          decoration: const InputDecoration(
                            labelText: 'Answer *',
                            alignLabelWithHint: true,
                          ),
                          validator: (val) => val == null || val.trim().isEmpty
                              ? 'Answer required'
                              : null,
                        ),
                        const SizedBox(height: 16),

                        // Category Dropdown
                        DropdownButtonFormField<String>(
                          initialValue: selectedCategory,
                          dropdownColor: AppColors.surfaceContainerHigh,
                          decoration: const InputDecoration(
                            labelText: 'Category *',
                          ),
                          items: categories.map((cat) {
                            return DropdownMenuItem(
                              value: cat,
                              child: Text(
                                cat[0].toUpperCase() + cat.substring(1),
                              ),
                            );
                          }).toList(),
                          onChanged: (val) {
                            if (val != null) {
                              setDialogState(() => selectedCategory = val);
                            }
                          },
                        ),
                        const SizedBox(height: 16),

                        // Order Index
                        TextFormField(
                          controller: orderController,
                          style: const TextStyle(color: AppColors.onSurface),
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Order / Priority (lower is first) *',
                          ),
                          validator: (val) {
                            if (val == null || val.trim().isEmpty) {
                              return 'Order required';
                            }
                            if (int.tryParse(val.trim()) == null) {
                              return 'Must be a valid integer';
                            }
                            return null;
                          },
                        ),
                        const SizedBox(height: 16),

                        // Active Toggle Switch
                        SwitchListTile(
                          title: const Text('Is Active & Visible'),
                          value: isActive,
                          activeThumbColor: AppColors.secondary,
                          contentPadding: EdgeInsets.zero,
                          onChanged: (val) {
                            setDialogState(() => isActive = val);
                          },
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Cancel'),
                ),
                ElevatedButton(
                  onPressed: () async {
                    if (!formKey.currentState!.validate()) return;

                    final Map<String, dynamic> data = {
                      'question': questionController.text.trim(),
                      'answer': answerController.text.trim(),
                      'category': selectedCategory,
                      'order': int.parse(orderController.text.trim()),
                      'isActive': isActive,
                    };

                    try {
                      if (faqId == null) {
                        final newDocRef = _firestore.collection('faqs').doc();
                        await newDocRef.set(data);
                      } else {
                        await _firestore
                            .collection('faqs')
                            .doc(faqId)
                            .update(data);
                      }
                      if (context.mounted) Navigator.pop(context);
                    } catch (e) {
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text('Failed to save FAQ: $e'),
                            backgroundColor: AppColors.error,
                          ),
                        );
                      }
                    }
                  },
                  child: const Text('Save'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Future<void> _deleteFaq(String faqId) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppColors.surfaceContainerHigh,
        title: const Text('Delete FAQ'),
        content: const Text(
          'Are you sure you want to delete this FAQ? This action is irreversible.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.error),
            child: const Text('Delete', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );

    if (confirm == true) {
      try {
        await _firestore.collection('faqs').doc(faqId).delete();
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Failed to delete FAQ: $e'),
              backgroundColor: AppColors.error,
            ),
          );
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Manage FAQs'),
        backgroundColor: AppColors.surface,
        foregroundColor: AppColors.onSurface,
      ),
      body: StreamBuilder<QuerySnapshot>(
        stream: _firestore.collection('faqs').orderBy('order').snapshots(),
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(
              child: Text(
                'Error: ${snapshot.error}',
                style: const TextStyle(
                  color: AppColors.error,
                  fontWeight: FontWeight.bold,
                ),
              ),
            );
          }

          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }

          final docs = snapshot.data?.docs ?? [];
          if (docs.isEmpty) {
            return Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(
                    Icons.help_outline,
                    size: 64,
                    color: AppColors.onSurfaceVariant,
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'No FAQs available.',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  ElevatedButton.icon(
                    onPressed: () => _showFaqFormDialog(),
                    icon: const Icon(Icons.add),
                    label: const Text('Create First FAQ'),
                  ),
                ],
              ),
            );
          }

          return ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: docs.length,
            itemBuilder: (context, index) {
              final doc = docs[index];
              final data = doc.data() as Map<String, dynamic>;
              final isActive = data['isActive'] as bool? ?? true;

              return Card(
                color: AppColors.surface,
                elevation: 0,
                margin: const EdgeInsets.only(bottom: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                  side: const BorderSide(color: AppColors.divider),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(16.0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.primaryContainer,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              (data['category'] ?? 'general').toUpperCase(),
                              style: const TextStyle(
                                fontSize: 9,
                                fontWeight: FontWeight.bold,
                                color: AppColors.primary,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            'Order: ${data['order']}',
                            style: const TextStyle(
                              fontSize: 12,
                              color: AppColors.onSurfaceVariant,
                            ),
                          ),
                          const Spacer(),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: isActive
                                  ? Colors.green.withValues(alpha: 0.15)
                                  : AppColors.error.withValues(alpha: 0.15),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              isActive ? 'ACTIVE' : 'INACTIVE',
                              style: TextStyle(
                                fontSize: 9,
                                fontWeight: FontWeight.bold,
                                color: isActive
                                    ? Colors.green
                                    : AppColors.error,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Text(
                        data['question'] ?? '',
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: AppColors.onSurface,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        data['answer'] ?? '',
                        style: const TextStyle(
                          fontSize: 14,
                          color: AppColors.onSurfaceVariant,
                          height: 1.4,
                        ),
                      ),
                      const SizedBox(height: 16),
                      const Divider(height: 1, color: AppColors.divider),
                      const SizedBox(height: 8),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          TextButton.icon(
                            onPressed: () => _deleteFaq(doc.id),
                            icon: const Icon(
                              Icons.delete_outline,
                              color: AppColors.error,
                              size: 18,
                            ),
                            label: const Text(
                              'Delete',
                              style: TextStyle(color: AppColors.error),
                            ),
                          ),
                          const SizedBox(width: 12),
                          ElevatedButton.icon(
                            onPressed: () => _showFaqFormDialog(
                              faqId: doc.id,
                              faqData: data,
                            ),
                            icon: const Icon(Icons.edit, size: 18),
                            label: const Text('Edit'),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppColors.secondary,
                              foregroundColor: Colors.white,
                              elevation: 0,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () => _showFaqFormDialog(),
        backgroundColor: AppColors.secondary,
        foregroundColor: Colors.white,
        child: const Icon(Icons.add),
      ),
    );
  }
}
