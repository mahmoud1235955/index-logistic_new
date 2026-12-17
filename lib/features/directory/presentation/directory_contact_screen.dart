import 'package:flutter/material.dart';

import '../../../core/localization/app_copy.dart';
import '../../../core/network/request_id.dart';
import '../../access/domain/auth_repository.dart';
import '../../community/domain/community_repository.dart';
import '../../community/presentation/community_screen.dart';
import '../../journeys/presentation/workspace_widgets.dart';
import '../domain/company.dart';

class DirectoryContactScreen extends StatefulWidget {
  const DirectoryContactScreen({
    super.key,
    required this.company,
    required this.copy,
    required this.repository,
  });

  final Company company;
  final AppCopy copy;
  final CommunityRepository repository;

  @override
  State<DirectoryContactScreen> createState() => _DirectoryContactScreenState();
}

class _DirectoryContactScreenState extends State<DirectoryContactScreen> {
  bool _busy = false;
  bool _loaded = false;
  List<CommunityRecord> _organizations = [];
  String? _organization;
  String? _contactId;
  String? _status;
  bool _needsConsent = false;
  AppCopy get copy => widget.copy;

  Future<void> _request() async {
    setState(() {
      _busy = true;
      _needsConsent = false;
    });
    try {
      if (!_loaded) {
        final response = await widget.repository.read('importer-organizations');
        if (!mounted) return;
        _organizations = (response['data'] as List).cast<CommunityRecord>();
        _loaded = true;
        if (_organizations.length > 1) {
          setState(() => _status = null);
          return;
        }
        if (_organizations.isNotEmpty) {
          _organization = _organizations.single['id'] as String;
        }
      }
      final result = await widget.repository.write(
        'directory/companies/${widget.company.id}/contact',
        {if (_organization != null) 'importerOrganizationId': _organization},
      );
      if (!mounted) return;
      setState(() {
        _contactId = result['state'] == 'accepted'
            ? result['id'] as String
            : null;
        _status = _contactId == null
            ? copy.local(
                'Contact request pending.',
                'طلب التواصل قيد الانتظار.',
              )
            : copy.local('Contact accepted.', 'تم قبول طلب التواصل.');
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _contactId = null;
        _needsConsent =
            error is AuthFailure && error.code == 'COMMUNITY_CONSENT_REQUIRED';
        _status = _needsConsent
            ? copy.local(
                'Contact consent is required.',
                'موافقة التواصل مطلوبة.',
              )
            : copy.local(
                'This contact request is unavailable. Check your organization’s eligibility or try again.',
                'طلب التواصل غير متاح. تحقق من أهلية مؤسستك أو حاول مجددًا.',
              );
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => WorkspacePage(
    title: widget.company.localizedName(copy.isArabic),
    children: [
      Text(
        copy.local(
          'The company representative must accept before messaging.',
          'يجب أن يقبل ممثل الشركة الطلب قبل المراسلة.',
        ),
      ),
      if (_organizations.length > 1)
        WorkspaceSelect(
          title: copy.local('Importer organization', 'مؤسسة المستورد'),
          options: _organizations.map((row) => row['id'] as String),
          selected: _organization,
          copy: copy,
          label: (id) =>
              _organizations.firstWhere((row) => row['id'] == id)['name']
                  as String,
          onChanged: (value) => setState(() {
            _organization = value;
            _contactId = null;
            _status = null;
          }),
        ),
      if (_busy) const LinearProgressIndicator(),
      if (_status != null) Semantics(liveRegion: true, child: Text(_status!)),
      FilledButton(
        onPressed: _busy || (_organizations.length > 1 && _organization == null)
            ? null
            : _request,
        child: Text(
          copy.local(
            'Request or check contact',
            'اطلب التواصل أو تحقق من حالته',
          ),
        ),
      ),
      if (_needsConsent)
        WorkspaceLink(
          label: copy.local('Contact consent', 'موافقة التواصل'),
          onTap: () => openWorkspace(
            context,
            CommunityScreen(copy: copy, screen: 'consent'),
          ),
        ),
      if (_contactId case final id?)
        WorkspaceLink(
          label: copy.local('Open conversation', 'افتح المحادثة'),
          onTap: () => openWorkspace(
            context,
            CommunityScreen(copy: copy, screen: 'contacts/$id/messages'),
          ),
        ),
      if (_contactId != null &&
          _organization != null &&
          widget.company.products.isNotEmpty)
        WorkspaceLink(
          label: copy.local('Send purchase request', 'أرسل طلب شراء'),
          onTap: () => openWorkspace(
            context,
            _PurchaseRequest(
              copy: copy,
              products: widget.company.products,
              companyId: widget.company.id!,
              contactId: _contactId!,
              repo: widget.repository,
            ),
          ),
        ),
    ],
  );
}

class _PurchaseRequest extends StatefulWidget {
  const _PurchaseRequest({
    required this.copy,
    required this.products,
    required this.companyId,
    required this.contactId,
    required this.repo,
  });

  final AppCopy copy;
  final List<CompanyProduct> products;
  final String companyId;
  final String contactId;
  final CommunityRepository repo;

  @override
  State<_PurchaseRequest> createState() => _PurchaseRequestState();
}

class _PurchaseRequestState extends State<_PurchaseRequest> {
  final _form = GlobalKey<FormState>();
  final _quantity = TextEditingController();
  final _unit = TextEditingController();
  final _specifications = TextEditingController();
  String? _productId, _lastDraft, _requestId, _notice;
  DateTime? _expiry;
  bool _busy = false, _sent = false;
  AppCopy get copy => widget.copy;

  @override
  void dispose() {
    _quantity.dispose();
    _unit.dispose();
    _specifications.dispose();
    super.dispose();
  }

  Future<void> _chooseExpiry() async {
    final now = DateTime.now();
    final tomorrow = DateTime(now.year, now.month, now.day + 1);
    final selected = await showDatePicker(
      context: context,
      initialDate: _expiry ?? tomorrow,
      firstDate: tomorrow,
      lastDate: tomorrow.add(const Duration(days: 360)),
    );
    if (mounted && selected != null) setState(() => _expiry = selected);
  }

  Future<void> _send() async {
    if (!_form.currentState!.validate() ||
        _productId == null ||
        _expiry == null) {
      return;
    }
    final payload = {
      'companyId': widget.companyId,
      'productId': _productId!,
      'quantity': _quantity.text.trim(),
      'unit': _unit.text.trim(),
      'specifications': _specifications.text.trim(),
      'expiresAt': DateTime(
        _expiry!.year,
        _expiry!.month,
        _expiry!.day,
        23,
        59,
      ).toUtc().toIso8601String(),
    };
    if (_lastDraft != payload.toString()) {
      _lastDraft = payload.toString();
      _requestId = createRequestId();
    }
    setState(() {
      _busy = true;
      _notice = null;
    });
    try {
      await widget.repo.write(
        'contacts/${widget.contactId}/purchase-requests',
        {...payload, 'clientMessageId': _requestId},
      );
      if (mounted) setState(() => _sent = true);
    } catch (_) {
      if (mounted) {
        setState(
          () => _notice = copy.local(
            'The request was not confirmed. Check your contact status and try again.',
            'لم يتم تأكيد الطلب. تحقق من حالة التواصل وأعد المحاولة.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => WorkspacePage(
    title: copy.local('Purchase request', 'طلب شراء'),
    children: [
      if (_sent)
        Semantics(
          liveRegion: true,
          child: Text(
            copy.local(
              'Purchase request sent in the conversation.',
              'تم إرسال طلب الشراء في المحادثة.',
            ),
          ),
        )
      else
        Form(
          key: _form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              WorkspaceSelect(
                title: copy.local('Product', 'المنتج'),
                options: widget.products.map((p) => p.id),
                selected: _productId,
                copy: copy,
                label: (id) {
                  final p = widget.products.firstWhere((row) => row.id == id);
                  return copy.local(p.nameEn, p.nameAr);
                },
                onChanged: (value) => setState(() => _productId = value),
              ),
              TextFormField(
                controller: _quantity,
                decoration: InputDecoration(
                  labelText: copy.local('Quantity', 'الكمية'),
                ),
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                validator: (value) =>
                    value != null &&
                        RegExp(
                          r'^(?:[1-9]\d{0,11}(?:\.\d{1,4})?|0\.\d{1,4})$',
                        ).hasMatch(value.trim()) &&
                        (double.tryParse(value.trim()) ?? 0) > 0
                    ? null
                    : copy.local(
                        'Enter a positive quantity.',
                        'أدخل كمية موجبة.',
                      ),
              ),
              TextFormField(
                controller: _unit,
                maxLength: 25,
                decoration: InputDecoration(
                  labelText: copy.local('Unit', 'الوحدة'),
                ),
                validator: _required,
              ),
              TextFormField(
                controller: _specifications,
                maxLength: 500,
                decoration: InputDecoration(
                  labelText: copy.local('Specifications', 'المواصفات'),
                ),
                validator: _required,
              ),
              WorkspaceLink(
                label: _expiry == null
                    ? copy.local('Choose expiry date', 'اختر تاريخ الانتهاء')
                    : MaterialLocalizations.of(
                        context,
                      ).formatShortDate(_expiry!),
                onTap: _chooseExpiry,
              ),
              if (_notice != null)
                Semantics(liveRegion: true, child: Text(_notice!)),
              if (_busy) const LinearProgressIndicator(),
              FilledButton(
                onPressed: _busy || _productId == null || _expiry == null
                    ? null
                    : _send,
                child: Text(
                  copy.local('Send to this supplier', 'أرسل إلى هذا المورد'),
                ),
              ),
            ],
          ),
        ),
    ],
  );

  String? _required(String? value) => value == null || value.trim().isEmpty
      ? copy.local('Required', 'مطلوب')
      : null;
}
