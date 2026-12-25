import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../theme/app_theme.dart';

class MyInfoScreen extends StatefulWidget {
  const MyInfoScreen({super.key});

  @override
  State<MyInfoScreen> createState() => _MyInfoScreenState();
}

class _MyInfoScreenState extends State<MyInfoScreen> {
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _phoneController = TextEditingController();
  final TextEditingController _addressController = TextEditingController();
  final TextEditingController _footerController = TextEditingController();

  String? _logoPath;
  bool _isLoading = true;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    _loadInfo();
  }

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    _addressController.dispose();
    _footerController.dispose();
    super.dispose();
  }

  Future<void> _loadInfo() async {
    final prefs = await SharedPreferences.getInstance();
    final savedLogo = prefs.getString('shop_logo_path');

    String? validLogoPath;
    if (savedLogo != null && savedLogo.isNotEmpty && File(savedLogo).existsSync()) {
      validLogoPath = savedLogo;
    }

    if (!mounted) return;
    setState(() {
      _nameController.text = prefs.getString('shop_name') ?? '';
      _phoneController.text = prefs.getString('shop_phone') ?? '';
      _addressController.text = prefs.getString('shop_address') ?? '';
      _footerController.text = prefs.getString('shop_footer') ?? '';
      _logoPath = validLogoPath;
      _isLoading = false;
    });
  }

  void _showSnack(String message, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError ? AppTheme.danger : AppTheme.primaryDark,
      ),
    );
  }

  Future<void> _pickLogo() async {
    try {
      final picker = ImagePicker();
      final picked = await picker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 800,
        maxHeight: 800,
        imageQuality: 85,
      );

      if (picked == null) return;

      final appDir = await getApplicationDocumentsDirectory();
      final ext = p.extension(picked.path).isEmpty ? '.png' : p.extension(picked.path);
      final targetPath = p.join(
        appDir.path,
        'shop_logo_${DateTime.now().millisecondsSinceEpoch}$ext',
      );

      final savedFile = await File(picked.path).copy(targetPath);

      if (_logoPath != null && _logoPath!.isNotEmpty) {
        final oldFile = File(_logoPath!);
        if (oldFile.existsSync()) {
          try {
            await oldFile.delete();
          } catch (_) {}
        }
      }

      if (!mounted) return;
      setState(() {
        _logoPath = savedFile.path;
      });
      _showSnack('تم اختيار الشعار، اضغط "حفظ المعلومات" لتأكيد الحفظ');
    } catch (_) {
      _showSnack('تعذر اختيار الصورة، يرجى المحاولة مرة أخرى', isError: true);
    }
  }

  Future<void> _removeLogo() async {
    if (_logoPath != null && _logoPath!.isNotEmpty) {
      final oldFile = File(_logoPath!);
      if (oldFile.existsSync()) {
        try {
          await oldFile.delete();
        } catch (_) {}
      }
    }
    setState(() {
      _logoPath = null;
    });
  }

  Future<void> _saveInfo() async {
    setState(() => _isSaving = true);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('shop_name', _nameController.text.trim());
      await prefs.setString('shop_phone', _phoneController.text.trim());
      await prefs.setString('shop_address', _addressController.text.trim());
      await prefs.setString('shop_footer', _footerController.text.trim());

      if (_logoPath != null && _logoPath!.isNotEmpty) {
        await prefs.setString('shop_logo_path', _logoPath!);
      } else {
        await prefs.remove('shop_logo_path');
      }

      if (!mounted) return;
      _showSnack('تم حفظ معلومات المحل والشعار بنجاح');
      Navigator.pop(context);
    } catch (_) {
      _showSnack('حدث خطأ أثناء الحفظ', isError: true);
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  Widget _buildLogoSection() {
    final hasLogo = _logoPath != null && File(_logoPath!).existsSync();

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: AppTheme.cardDecoration(),
      child: Column(
        children: [
          const Text(
            'شعار المحل / الشركة',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.bold,
              color: AppTheme.textPrimary,
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            'يظهر الشعار أعلى الفاتورة عند المشاركة أو الطباعة',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 12.5,
              color: AppTheme.textSecondary,
            ),
          ),
          const SizedBox(height: 14),
          InkWell(
            onTap: _pickLogo,
            borderRadius: BorderRadius.circular(16),
            child: Container(
              width: 120,
              height: 120,
              decoration: BoxDecoration(
                color: AppTheme.background,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: hasLogo ? AppTheme.primary : AppTheme.border,
                  width: 1.5,
                ),
              ),
              clipBehavior: Clip.antiAlias,
              child: hasLogo
                  ? Image.file(
                      File(_logoPath!),
                      fit: BoxFit.contain,
                    )
                  : Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.add_photo_alternate_outlined,
                          size: 38,
                          color: AppTheme.primary.withValues(alpha: 0.7),
                        ),
                        const SizedBox(height: 6),
                        const Text(
                          'اختر شعاراً',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: AppTheme.primary,
                          ),
                        ),
                      ],
                    ),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              OutlinedButton.icon(
                onPressed: _pickLogo,
                icon: const Icon(Icons.photo_library_outlined, size: 18),
                label: Text(hasLogo ? 'تغيير الشعار' : 'اختيار من المعرض'),
              ),
              if (hasLogo) ...[
                const SizedBox(width: 10),
                OutlinedButton.icon(
                  onPressed: _removeLogo,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppTheme.danger,
                    side: const BorderSide(color: AppTheme.danger),
                  ),
                  icon: const Icon(Icons.delete_outline_rounded, size: 18),
                  label: const Text('حذف'),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('معلوماتي والشعار'),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                _buildLogoSection(),
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: AppTheme.cardDecoration(),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'بيانات الفاتورة',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                          color: AppTheme.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 14),
                      TextField(
                        controller: _nameController,
                        textInputAction: TextInputAction.next,
                        decoration: const InputDecoration(
                          labelText: 'اسم المحل / الشركة',
                          hintText: 'مثلاً: مركز الصيانة والهواتف',
                          prefixIcon: Icon(Icons.store_rounded),
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _phoneController,
                        keyboardType: TextInputType.phone,
                        textInputAction: TextInputAction.next,
                        decoration: const InputDecoration(
                          labelText: 'رقم الهاتف / واتساب',
                          hintText: 'مثلاً: 09xxxxxxxx',
                          prefixIcon: Icon(Icons.phone_outlined),
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _addressController,
                        textInputAction: TextInputAction.next,
                        decoration: const InputDecoration(
                          labelText: 'العنوان',
                          hintText: 'المدينة - الشارع',
                          prefixIcon: Icon(Icons.location_on_outlined),
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _footerController,
                        maxLines: 2,
                        decoration: const InputDecoration(
                          labelText: 'ملاحظة أسفل الفاتورة (اختياري)',
                          hintText: 'مثلاً: شكراً لتعاملكم معنا',
                          prefixIcon: Icon(Icons.notes_rounded),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),
                SizedBox(
                  height: 50,
                  child: ElevatedButton.icon(
                    onPressed: _isSaving ? null : _saveInfo,
                    icon: _isSaving
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.save_rounded),
                    label: Text(
                      _isSaving ? 'جاري الحفظ...' : 'حفظ المعلومات',
                      style: const TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
              ],
            ),
    );
  }
}