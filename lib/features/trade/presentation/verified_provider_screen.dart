import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/localization/app_copy.dart';
import '../../journeys/presentation/workspace_widgets.dart';
import '../data/http_tariffs.dart';

enum VerifiedProvider {
  freight('freight-cost', 'Verified freight reference', 'مرجع الشحن الموثق'),
  dangerousGoods(
    'dangerous-goods',
    'Verified dangerous-goods reference',
    'مرجع البضائع الخطرة الموثق',
  ),
  coldChain(
    'cold-chain',
    'Verified cold-chain reference',
    'مرجع سلسلة التبريد الموثق',
  ),
  cbam('cbam', 'Verified CBAM reference', 'مرجع CBAM الموثق');

  const VerifiedProvider(this.route, this.english, this.arabic);
  final String route, english, arabic;

  List<_Field> get _fields => switch (this) {
    freight => const [
      _Field('origin', 'Origin code', 'رمز المنشأ'),
      _Field('destination', 'Destination code', 'رمز الوجهة'),
      _Field(
        'transport',
        'Transport mode',
        'وسيلة النقل',
        choices: ['sea', 'air', 'road'],
      ),
      _Field('currency', 'Currency code', 'رمز العملة', kind: 'currency'),
      _Field('service', 'Carrier service code', 'رمز خدمة الناقل'),
      _Field(
        'grossKg',
        'Gross weight (kg)',
        'الوزن القائم (كجم)',
        kind: 'positive',
        input: true,
        optional: true,
      ),
      _Field(
        'volumeM3',
        'Volume (m³)',
        'الحجم (م³)',
        kind: 'positive',
        input: true,
        optional: true,
      ),
      _Field(
        'distanceKm',
        'Distance (km)',
        'المسافة (كم)',
        kind: 'positive',
        input: true,
        optional: true,
      ),
      _Field(
        'equipmentCount',
        'Equipment count',
        'عدد وحدات المعدات',
        kind: 'count',
        input: true,
        optional: true,
      ),
    ],
    dangerousGoods => const [
      _Field(
        'framework',
        'Regulatory framework',
        'الإطار التنظيمي',
        choices: ['icao', 'iata', 'imdg', 'adr', 'nationalRoad'],
      ),
      _Field(
        'jurisdiction',
        'Jurisdiction code',
        'رمز الولاية التنظيمية',
        kind: 'country',
      ),
      _Field('operator', 'Operator code', 'رمز المشغل'),
      _Field('classificationRef', 'Classification reference', 'مرجع التصنيف'),
    ],
    coldChain => const [
      _Field(
        'jurisdiction',
        'Jurisdiction code',
        'رمز الولاية التنظيمية',
        kind: 'country',
      ),
      _Field('commodity', 'Commodity code', 'رمز السلعة'),
      _Field('form', 'Commodity form code', 'رمز شكل السلعة'),
      _Field('packaging', 'Packaging code', 'رمز التغليف'),
      _Field('protocol', 'Protocol code', 'رمز البروتوكول'),
      _Field(
        'targetMinC',
        'Minimum (°C)',
        'الحد الأدنى (°C)',
        kind: 'temperature',
        input: true,
      ),
      _Field(
        'targetMaxC',
        'Maximum (°C)',
        'الحد الأقصى (°C)',
        kind: 'temperature',
        input: true,
      ),
    ],
    cbam => const [
      _Field(
        'origin',
        'Origin country code',
        'رمز بلد المنشأ',
        kind: 'country',
      ),
      _Field(
        'cnCode',
        'Eight-digit CN code',
        'رمز CN المكون من ثمانية أرقام',
        kind: 'cn',
      ),
      _Field('method', 'Method code', 'رمز المنهجية'),
      _Field('boundary', 'Calculation boundary code', 'رمز حدود الحساب'),
      _Field(
        'tonnes',
        'Product mass (tonnes)',
        'كتلة المنتج (طن)',
        kind: 'positive',
        input: true,
      ),
    ],
  };
}

class _Field {
  const _Field(
    this.key,
    this.english,
    this.arabic, {
    this.kind = 'code',
    this.input = false,
    this.optional = false,
    this.choices = const [],
  });
  final String key, english, arabic, kind;
  final bool input, optional;
  final List<String> choices;

  Object parse(String raw) {
    var value = raw.trim();
    if (choices.isNotEmpty) {
      if (!choices.contains(value)) throw const FormatException();
      return value;
    }
    if (kind == 'country' || kind == 'currency') value = value.toUpperCase();
    final pattern = switch (kind) {
      'country' => r'^[A-Z]{2}$',
      'currency' => r'^[A-Z]{3}$',
      'cn' => r'^\d{8}$',
      'count' => r'^[1-9]\d{0,3}$',
      'positive' => r'^\d{1,12}(\.\d{1,6})?$',
      'temperature' => r'^-?\d{1,3}(\.\d{1,6})?$',
      _ => r'^[A-Za-z0-9][A-Za-z0-9_-]{0,49}$',
    };
    if (!RegExp(pattern).hasMatch(value)) throw const FormatException();
    if (kind == 'count') {
      final count = int.parse(value);
      if (count > 1000) throw const FormatException();
      return count;
    }
    if (kind == 'positive' && !RegExp('[1-9]').hasMatch(value)) {
      throw const FormatException();
    }
    return value;
  }
}

class VerifiedProviderLink extends StatelessWidget {
  const VerifiedProviderLink({
    super.key,
    required this.copy,
    required this.provider,
    this.initial = const {},
  });
  final AppCopy copy;
  final VerifiedProvider provider;
  final Map<String, String> initial;

  @override
  Widget build(BuildContext context) {
    final api = context.read<CalculatorApi?>();
    if (api == null) return const SizedBox.shrink();
    return WorkspaceLink(
      label: copy.local(provider.english, provider.arabic),
      onTap: () => openWorkspace(
        context,
        BlocProvider(
          create: (_) => _LookupCubit(api, provider),
          child: _LookupScreen(copy, provider, initial),
        ),
      ),
    );
  }
}

typedef _Lookup = ({bool busy, String? status, Map<String, Object?>? result});

class _LookupCubit extends Cubit<_Lookup> {
  _LookupCubit(this.api, this.provider)
    : super((busy: false, status: null, result: null));
  final CalculatorApi api;
  final VerifiedProvider provider;

  void clear() {
    if (!state.busy && state.status != null) {
      emit((busy: false, status: null, result: null));
    }
  }

  Future<void> run(Map<String, String> values) async {
    if (state.busy) return;
    final scope = <String, Object>{}, input = <String, Object>{};
    try {
      for (final field in provider._fields) {
        final value = values[field.key] ?? '';
        if (!field.optional || value.trim().isNotEmpty) {
          (field.input ? input : scope)[field.key] = field.parse(value);
        }
      }
      if (provider == VerifiedProvider.dangerousGoods) {
        scope['mode'] = switch (scope['framework']) {
          'icao' || 'iata' => 'air',
          'imdg' => 'sea',
          _ => 'road',
        };
      }
      final date = values['asOf'] ?? '';
      if (!RegExp(r'^\d{4}-\d\d-\d\d$').hasMatch(date) ||
          (DateTime.tryParse(date)?.toIso8601String().startsWith(date) !=
              true)) {
        throw const FormatException();
      }
      if (provider == VerifiedProvider.coldChain &&
          num.parse(input['targetMinC'] as String) >
              num.parse(input['targetMaxC'] as String)) {
        throw const FormatException();
      }
      emit((busy: true, status: null, result: null));
      final result = await api.lookup(provider.route, {
        'asOf': date,
        'scope': scope,
        ...input,
      });
      if (!isClosed) {
        if (result != null &&
            (result['data'] is! Map ||
                result['source'] is! Map ||
                ((result['source'] as Map)['url']) is! String)) {
          throw StateError('Invalid reference response');
        }
        emit((
          busy: false,
          status: result == null ? 'unavailable' : 'success',
          result: result,
        ));
      }
    } on FormatException {
      if (!isClosed) {
        emit((
          busy: false,
          status: state.busy ? 'error' : 'invalid',
          result: null,
        ));
      }
    } catch (_) {
      if (!isClosed) emit((busy: false, status: 'error', result: null));
    }
  }
}

class _LookupScreen extends StatefulWidget {
  const _LookupScreen(this.copy, this.provider, this.initial);
  final AppCopy copy;
  final VerifiedProvider provider;
  final Map<String, String> initial;

  @override
  State<_LookupScreen> createState() => _LookupScreenState();
}

class _LookupScreenState extends State<_LookupScreen> {
  late final values = {
    'asOf': DateTime.now().toIso8601String().substring(0, 10),
    ...widget.initial,
  };
  AppCopy get copy => widget.copy;
  VerifiedProvider get provider => widget.provider;

  @override
  Widget build(BuildContext context) => BlocBuilder<_LookupCubit, _Lookup>(
    builder: (context, state) {
      final cubit = context.read<_LookupCubit>();
      void edit(String key, String value) {
        values[key] = value;
        cubit.clear();
      }

      final result = state.result;
      return WorkspacePage(
        icon: Icons.fact_check_outlined,
        title: copy.local(provider.english, provider.arabic),
        children: [
          WorkspaceNotice(
            copy: copy,
            message: copy.local(
              'Enter the exact codes from your reference material. Missing verified coverage returns unavailable.',
              'أدخل الرموز الدقيقة من مرجعك. عند غياب التغطية الموثقة، تظهر النتيجة على أنها غير متاحة.',
            ),
          ),
          if (provider == VerifiedProvider.dangerousGoods)
            Text(
              copy.local(
                'Specialist review is required.',
                'يلزم إجراء مراجعة متخصصة.',
              ),
            ),
          if (provider == VerifiedProvider.cbam)
            Text(
              copy.local(
                'CBAM charges and compliance determinations are unavailable.',
                'رسوم CBAM وقرارات الامتثال غير متاحة.',
              ),
            ),
          for (final field in [
            _Field('asOf', 'Date (YYYY-MM-DD)', 'التاريخ (YYYY-MM-DD)'),
            ...provider._fields,
          ])
            if (field.choices.isEmpty)
              TextFormField(
                key: ValueKey(field.key),
                enabled: !state.busy,
                initialValue: values[field.key],
                maxLength: 50,
                textDirection: TextDirection.ltr,
                decoration: InputDecoration(
                  labelText: copy.local(field.english, field.arabic),
                  helperText: field.optional
                      ? copy.local('Optional', 'اختياري')
                      : null,
                ),
                onChanged: (value) => edit(field.key, value),
              )
            else
              DropdownButtonFormField<String>(
                key: ValueKey(field.key),
                initialValue: field.choices.contains(values[field.key])
                    ? values[field.key]
                    : null,
                decoration: InputDecoration(
                  labelText: copy.local(field.english, field.arabic),
                ),
                items: field.choices
                    .map(
                      (value) =>
                          DropdownMenuItem(value: value, child: Text(value)),
                    )
                    .toList(),
                onChanged: state.busy
                    ? null
                    : (value) => edit(field.key, value ?? ''),
              ),
          FilledButton(
            onPressed: state.busy ? null : () => cubit.run(values),
            child: Text(
              copy.local('Check verified coverage', 'تحقق من التغطية الموثقة'),
            ),
          ),
          if (state.busy) const LinearProgressIndicator(),
          if (state.status case final status? when status != 'success')
            Semantics(
              liveRegion: true,
              child: Text(switch (status) {
                'invalid' => copy.local(
                  'Check the required fields and formats.',
                  'راجع الحقول المطلوبة وتنسيقاتها.',
                ),
                'unavailable' => copy.local(
                  'Verified result unavailable for these inputs.',
                  'لا تتوفر نتيجة موثقة لهذه المدخلات.',
                ),
                _ => copy.local(
                  'Lookup unavailable. Try again.',
                  'خدمة البحث غير متاحة. حاول مرة أخرى.',
                ),
              }),
            ),
          if (result != null) ..._result(result),
        ],
      );
    },
  );

  List<Widget> _result(Map<String, Object?> result) {
    final source = result['source'] as Map;
    final data = result['data'] as Map;
    return [
      Text(switch (provider) {
        VerifiedProvider.freight => copy.local(
          'Reference estimate: ${data['amount']} ${data['currency']}',
          'تقدير مرجعي: ${data['amount']} ${data['currency']}',
        ),
        VerifiedProvider.dangerousGoods => copy.local(
          'Verified reference found. Specialist review required.',
          'تم العثور على مرجع موثق. يلزم إجراء مراجعة متخصصة.',
        ),
        VerifiedProvider.coldChain =>
          '${copy.local(data['rangeComparison'] == 'withinReference' ? 'Within reference range' : 'Outside reference range', data['rangeComparison'] == 'withinReference' ? 'ضمن النطاق المرجعي' : 'خارج النطاق المرجعي')}: ${data['minC']} – ${data['maxC']} °C',
        VerifiedProvider.cbam => copy.local(
          'Reference embedded emissions: ${data['embeddedEmissionsTco2e']} tCO₂e',
          'الانبعاثات المضمنة المرجعية: ${data['embeddedEmissionsTco2e']} طن مكافئ CO₂',
        ),
      }),
      if (provider == VerifiedProvider.freight)
        for (final (key, label) in [
          ('included', copy.local('Included', 'مشمول')),
          ('excluded', copy.local('Excluded', 'مستثنى')),
        ])
          if ((data[key] as List?)?.isNotEmpty == true)
            Text('$label · ${(data[key] as List).join(', ')}'),
      Text('${source['title']} · ${source['edition']} · ${source['version']}'),
      Text('${source['effectiveFrom']} – ${source['effectiveThrough']}'),
      SelectableText(source['url'] as String, textDirection: TextDirection.ltr),
    ];
  }
}
