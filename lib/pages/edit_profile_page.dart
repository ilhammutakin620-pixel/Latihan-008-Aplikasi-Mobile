import 'package:flutter/material.dart';
import 'package:login_firebase/services/api_service.dart';

class EditProfilePage extends StatefulWidget {
  final Map<String, dynamic> initialProfile;

  const EditProfilePage({super.key, required this.initialProfile});

  @override
  State<EditProfilePage> createState() => _EditProfilePageState();
}

class _EditProfilePageState extends State<EditProfilePage> {
  final _formKey = GlobalKey<FormState>();

  late final TextEditingController _nameCtrl;
  late final TextEditingController _nimCtrl;
  late final TextEditingController _prodiCtrl;
  late final TextEditingController _angkatanCtrl;
  late final TextEditingController _phoneCtrl;
  late final TextEditingController _alamatCtrl;

  bool _isSaving = false;
  String? _generalError;
  Map<String, String> _fieldErrors = {};

  @override
  void initState() {
    super.initState();
    final p = widget.initialProfile;
    _nameCtrl = TextEditingController(text: p['name']?.toString() ?? '');
    _nimCtrl = TextEditingController(text: p['nim']?.toString() ?? '');
    _prodiCtrl = TextEditingController(text: p['prodi']?.toString() ?? '');
    _angkatanCtrl = TextEditingController(
      text: p['angkatan'] != null ? p['angkatan'].toString() : '',
    );
    _phoneCtrl = TextEditingController(text: p['phone']?.toString() ?? '');
    _alamatCtrl = TextEditingController(text: p['alamat']?.toString() ?? '');
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _nimCtrl.dispose();
    _prodiCtrl.dispose();
    _angkatanCtrl.dispose();
    _phoneCtrl.dispose();
    _alamatCtrl.dispose();
    super.dispose();
  }

  Future<void> _saveProfile() async {
    FocusScope.of(context).unfocus();
    setState(() {
      _generalError = null;
      _fieldErrors = {};
    });

    if (!_formKey.currentState!.validate()) return;

    final angkatanText = _angkatanCtrl.text.trim();
    final angkatanVal =
        angkatanText.isEmpty ? null : int.tryParse(angkatanText);
    if (angkatanText.isNotEmpty && angkatanVal == null) {
      setState(() {
        _fieldErrors = {'angkatan': 'Angkatan harus berupa angka tahun (mis. 2024)'};
      });
      return;
    }

    setState(() => _isSaving = true);

    try {
      final updated = await ApiService.updateProfile(
        name: _nameCtrl.text.trim(),
        nim: _nimCtrl.text.trim(),
        prodi: _prodiCtrl.text.trim(),
        angkatan: angkatanVal,
        phone: _phoneCtrl.text.trim(),
        alamat: _alamatCtrl.text.trim(),
      );

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Profil berhasil disimpan ke server MySQL!'),
          backgroundColor: Colors.green,
        ),
      );
      Navigator.pop(context, updated);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _generalError = e.message;
        _fieldErrors = e.errors;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _generalError = e.toString());
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  InputDecoration _inputDecoration({
    required String label,
    required String hint,
    required IconData icon,
    String? serverError,
  }) {
    return InputDecoration(
      labelText: label,
      hintText: hint,
      prefixIcon: Icon(icon),
      errorText: serverError,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      filled: true,
    );
  }

  @override
  Widget build(BuildContext context) {
    final email = widget.initialProfile['email']?.toString() ?? '-';

    return Scaffold(
      appBar: AppBar(
        title: const Text('Ubah Profil'),
        centerTitle: true,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Card(
                    elevation: 0,
                    color: Theme.of(context)
                        .colorScheme
                        .primaryContainer
                        .withValues(alpha: 0.45),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: ListTile(
                      leading: const Icon(Icons.alternate_email_rounded),
                      title: const Text(
                        'Email Akun (Firebase)',
                        style: TextStyle(fontSize: 12),
                      ),
                      subtitle: Text(
                        email,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),

                  if (_generalError != null) ...[
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.red.shade50,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: Colors.red.shade300),
                      ),
                      child: Row(
                        children: [
                          Icon(Icons.error_outline, color: Colors.red.shade700),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              _generalError!,
                              style: TextStyle(
                                color: Colors.red.shade900,
                                fontSize: 13,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],

                  TextFormField(
                    controller: _nameCtrl,
                    enabled: !_isSaving,
                    textCapitalization: TextCapitalization.words,
                    decoration: _inputDecoration(
                      label: 'Nama Lengkap',
                      hint: 'Contoh: Muhammad Ilham Muttaqim',
                      icon: Icons.person_outline_rounded,
                      serverError: _fieldErrors['name'],
                    ),
                    validator: (v) {
                      if (v != null && v.trim().length > 100) {
                        return 'Nama maksimal 100 karakter';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 14),

                  TextFormField(
                    controller: _nimCtrl,
                    enabled: !_isSaving,
                    decoration: _inputDecoration(
                      label: 'NIM',
                      hint: 'Contoh: 1124160073',
                      icon: Icons.badge_outlined,
                      serverError: _fieldErrors['nim'],
                    ),
                    validator: (v) {
                      final trimmed = v?.trim() ?? '';
                      if (trimmed.isNotEmpty &&
                          !RegExp(r'^[0-9A-Za-z]{5,20}$').hasMatch(trimmed)) {
                        return 'NIM 5-20 karakter (huruf/angka saja)';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 14),

                  TextFormField(
                    controller: _prodiCtrl,
                    enabled: !_isSaving,
                    textCapitalization: TextCapitalization.words,
                    decoration: _inputDecoration(
                      label: 'Program Studi',
                      hint: 'Contoh: Teknik Informatika',
                      icon: Icons.school_outlined,
                      serverError: _fieldErrors['prodi'],
                    ),
                  ),
                  const SizedBox(height: 14),

                  TextFormField(
                    controller: _angkatanCtrl,
                    enabled: !_isSaving,
                    keyboardType: TextInputType.number,
                    decoration: _inputDecoration(
                      label: 'Angkatan',
                      hint: 'Contoh: 2024',
                      icon: Icons.calendar_today_outlined,
                      serverError: _fieldErrors['angkatan'],
                    ),
                    validator: (v) {
                      final trimmed = v?.trim() ?? '';
                      if (trimmed.isEmpty) return null;
                      final yr = int.tryParse(trimmed);
                      if (yr == null || yr < 1990 || yr > 2100) {
                        return 'Angkatan harus tahun valid (1990-2100)';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 14),

                  TextFormField(
                    controller: _phoneCtrl,
                    enabled: !_isSaving,
                    keyboardType: TextInputType.phone,
                    decoration: _inputDecoration(
                      label: 'Nomor HP',
                      hint: 'Contoh: 085693446971',
                      icon: Icons.phone_outlined,
                      serverError: _fieldErrors['phone'],
                    ),
                    validator: (v) {
                      final trimmed = v?.trim() ?? '';
                      if (trimmed.isNotEmpty &&
                          !RegExp(r'^[0-9+\-\s]{8,20}$').hasMatch(trimmed)) {
                        return 'Nomor HP tidak valid (8-20 digit)';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 14),

                  TextFormField(
                    controller: _alamatCtrl,
                    enabled: !_isSaving,
                    maxLines: 2,
                    decoration: _inputDecoration(
                      label: 'Alamat',
                      hint: 'Contoh: Tangerang, Banten',
                      icon: Icons.location_on_outlined,
                      serverError: _fieldErrors['alamat'],
                    ),
                  ),
                  const SizedBox(height: 24),

                  FilledButton.icon(
                    onPressed: _isSaving ? null : _saveProfile,
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 15),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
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
                      _isSaving ? 'Menyimpan...' : 'Simpan Perubahan',
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
