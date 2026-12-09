import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/localization/app_copy.dart';
import '../../../core/widgets/adaptive_content.dart';
import '../../claims/presentation/private_pdf_save.dart';
import '../domain/freight_repository.dart';
import 'freight_cubit.dart';
import 'freight_tracker.dart' show freightFeedback, freightStatus;
import 'workspace_widgets.dart';

class LeopardCustomerWorkspace extends StatelessWidget {
  const LeopardCustomerWorkspace({
    super.key,
    required this.copy,
    required this.path,
    required this.repository,
    required this.canWrite,
  });

  final AppCopy copy;
  final String path;
  final FreightRepository repository;
  final bool canWrite;

  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (_) => FreightCubit(repository)..load(path),
    child: _CustomerDetails(copy: copy, path: path, canWrite: canWrite),
  );
}

class _CustomerDetails extends StatefulWidget {
  const _CustomerDetails({
    required this.copy,
    required this.path,
    required this.canWrite,
  });
  final AppCopy copy;
  final String path;
  final bool canWrite;

  @override
  State<_CustomerDetails> createState() => _CustomerDetailsState();
}

class _CustomerDetailsState extends State<_CustomerDetails> {
  final _subject = TextEditingController();
  final _message = TextEditingController();
  String? _submission;
  String? _previous;
  bool _downloading = false;

  @override
  void dispose() {
    _subject.dispose();
    _message.dispose();
    super.dispose();
  }

  String _uuid() {
    final random = Random.secure();
    final bytes = List.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 15) | 64;
    bytes[8] = (bytes[8] & 63) | 128;
    final hex = bytes
        .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
        .join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-'
        '${hex.substring(16, 20)}-${hex.substring(20)}';
  }

  Future<void> _submit(FreightCubit cubit) async {
    final subject = _subject.text.trim();
    final message = _message.text.trim();
    if (subject.isEmpty || message.isEmpty) return;
    final fingerprint = '$subject\u0000$message';
    if (_previous != fingerprint) {
      _previous = fingerprint;
      _submission = _uuid();
    }
    await cubit.write('${widget.path}/support', {
      'eventKey': _submission,
      'subject': subject,
      'message': message,
    }, reload: widget.path);
    if (mounted && cubit.state.error == null) {
      _subject.clear();
      _message.clear();
      _previous = null;
      _submission = null;
    }
  }

  String _status(Object? value) => switch (value) {
    'booked' => widget.copy.local('Booked', 'تم الحجز'),
    'inTransit' => widget.copy.local('In transit', 'قيد النقل'),
    'arrived' => widget.copy.local('Arrived', 'وصلت'),
    'delivered' => widget.copy.local('Delivered', 'تم التسليم'),
    'exception' => widget.copy.local('Exception reported', 'تم تسجيل مشكلة'),
    'offered' => widget.copy.local('Offered', 'متاح'),
    'withdrawn' => widget.copy.local('Withdrawn', 'مسحوب'),
    'expired' => widget.copy.local('Expired', 'منتهي'),
    'open' => widget.copy.local('Open', 'مفتوح'),
    'waiting' => widget.copy.local('Waiting', 'قيد الانتظار'),
    'resolved' => widget.copy.local('Resolved', 'تم الحل'),
    _ => widget.copy.unavailable,
  };

  Future<void> _download(FreightDocuments repository, String id) async {
    setState(() => _downloading = true);
    try {
      await saveCommunityFile(
        'attachment.pdf',
        'application/pdf',
        () => repository.downloadDocument('${widget.path}/documents/$id'),
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(widget.copy.unavailable)));
      }
    } finally {
      if (mounted) setState(() => _downloading = false);
    }
  }

  @override
  Widget build(BuildContext context) => BlocBuilder<FreightCubit, FreightState>(
    builder: (context, state) {
      final copy = widget.copy;
      final cubit = context.read<FreightCubit>();
      final data = state.data;
      final shipment = data['shipment'] as Map?;
      final quote = data['quotation'] as Map?;
      final documents =
          (data['documents'] as List?)?.whereType<Map>() ?? const <Map>[];
      final support =
          (data['support'] as List?)?.whereType<Map>() ?? const <Map>[];
      final history =
          (data['history'] as List?)?.whereType<Map>() ?? const <Map>[];
      final repository = cubit.repo;
      final downloader = repository is FreightDocuments
          ? repository as FreightDocuments
          : null;
      return WorkspacePage(
        title: copy.local(
          'Leopard shipment and support',
          'شحنة ليوبارد والدعم',
        ),
        icon: Icons.local_shipping_outlined,
        children: [
          ...freightFeedback(copy, state, () => cubit.load(widget.path)),
          if (data['reference'] case final String reference) ...[
            SelectableText(reference, textDirection: TextDirection.ltr),
            if (history.isNotEmpty)
              ContentPanel(
                title: copy.local('Request history', 'سجل الطلب'),
                children: [
                  for (final item in history)
                    LabelValue(
                      freightStatus(copy, item['status']),
                      item['createdAt'].toString(),
                    ),
                ],
              ),
            ContentPanel(
              title: copy.local('Shipment tracking', 'تتبع الشحنة'),
              children: [
                if (shipment == null)
                  Text(
                    copy.local(
                      'No authorized shipment update is available yet.',
                      'لا يوجد تحديث مصرح به للشحنة حتى الآن.',
                    ),
                  )
                else ...[
                  LabelValue(
                    copy.local('Status', 'الحالة'),
                    _status(shipment['status']),
                  ),
                  LabelValue(
                    copy.local('Shipment reference', 'مرجع الشحنة'),
                    shipment['shipmentRef'].toString(),
                  ),
                  if (shipment['trackingRef'] case final String tracking)
                    LabelValue(
                      copy.local('Tracking reference', 'مرجع التتبع'),
                      tracking,
                    ),
                  if (shipment['etd'] case final String etd)
                    LabelValue(
                      copy.local('Estimated departure', 'المغادرة المتوقعة'),
                      etd,
                    ),
                  if (shipment['eta'] case final String eta)
                    LabelValue(
                      copy.local('Estimated arrival', 'الوصول المتوقع'),
                      eta,
                    ),
                  for (final milestone
                      in (shipment['milestones'] as List).whereType<Map>())
                    LabelValue(
                      _status(milestone['status']),
                      milestone['at'].toString(),
                    ),
                ],
              ],
            ),
            ContentPanel(
              title: copy.local('Leopard quotation', 'عرض سعر ليوبارد'),
              children: [
                if (quote == null)
                  Text(
                    copy.local(
                      'No authorized quotation yet.',
                      'لا يوجد عرض سعر مصرح به حتى الآن.',
                    ),
                  )
                else ...[
                  LabelValue(
                    copy.local('Status', 'الحالة'),
                    _status(quote['status']),
                  ),
                  if (quote['status'] == 'offered') ...[
                    LabelValue(
                      copy.local('Price', 'السعر'),
                      '${quote['amount']} ${quote['currency']}',
                    ),
                    LabelValue(
                      copy.local('Valid until', 'صالح حتى'),
                      quote['validUntil'].toString(),
                    ),
                    Text(quote['terms'].toString()),
                  ],
                ],
              ],
            ),
            ContentPanel(
              title: copy.local('Authorized documents', 'المستندات المصرح بها'),
              children: [
                if (documents.isEmpty || downloader == null)
                  Text(
                    copy.local(
                      'No documents are available.',
                      'لا توجد مستندات متاحة.',
                    ),
                  )
                else
                  for (final doc in documents)
                    OutlinedButton.icon(
                      icon: const Icon(Icons.download_outlined),
                      onPressed: _downloading
                          ? null
                          : () => _download(downloader, doc['id'] as String),
                      label: Text(switch (doc['kind']) {
                        'shipping' => copy.local(
                          'Shipping PDF',
                          'مستند شحن PDF',
                        ),
                        'commercial' => copy.local(
                          'Commercial PDF',
                          'مستند تجاري PDF',
                        ),
                        _ => copy.local('Supporting PDF', 'مستند داعم PDF'),
                      }),
                    ),
              ],
            ),
            ContentPanel(
              title: copy.local('Customer support', 'دعم العملاء'),
              children: [
                if (support.isEmpty)
                  Text(
                    copy.local(
                      'No support messages yet.',
                      'لا توجد رسائل دعم حتى الآن.',
                    ),
                  ),
                for (final item in support)
                  if (item['payload'] case final Map payload) ...[
                    if (payload['subject'] case final String subject)
                      Text(subject)
                    else
                      Text(copy.local('Support response', 'رد الدعم')),
                    Text(payload['message'].toString()),
                    Text(_status(payload['status'])),
                    if (payload['ticketRef'] case final String ticket)
                      SelectableText(ticket, textDirection: TextDirection.ltr),
                    const Divider(),
                  ],
                if (widget.canWrite) ...[
                  TextField(
                    controller: _subject,
                    maxLength: 120,
                    decoration: InputDecoration(
                      labelText: copy.local('Subject', 'الموضوع'),
                    ),
                  ),
                  TextField(
                    controller: _message,
                    maxLength: 1000,
                    maxLines: 4,
                    decoration: InputDecoration(
                      labelText: copy.local('Support message', 'رسالة الدعم'),
                    ),
                  ),
                  ListenableBuilder(
                    listenable: Listenable.merge([_subject, _message]),
                    builder: (context, child) => FilledButton(
                      onPressed:
                          state.busy ||
                              _subject.text.trim().isEmpty ||
                              _message.text.trim().isEmpty
                          ? null
                          : () => _submit(cubit),
                      child: child,
                    ),
                    child: Text(
                      copy.local(
                        'Send to Leopard support',
                        'أرسل إلى دعم ليوبارد',
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ],
      );
    },
  );
}
