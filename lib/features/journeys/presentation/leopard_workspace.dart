import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/localization/app_copy.dart';
import '../../../core/widgets/adaptive_content.dart';
import '../../directory/domain/trade_explorer_repository.dart';
import '../domain/commercial_models.dart';
import '../domain/freight_repository.dart';
import '../domain/local_workspace.dart';
import 'commercial_board.dart';
import 'global_trade_explorer.dart';
import 'quote_workspace.dart';
import 'workspace_widgets.dart';

enum _Service { sea, air, road, customs, trade, logistics }

enum _Feed { alfalfa, maize, soybeanMeal }

class LeopardWorkspace extends StatelessWidget {
  const LeopardWorkspace({
    super.key,
    required this.copy,
    required this.workspace,
  });
  final AppCopy copy;
  final LocalWorkspace workspace;

  String _service(_Service service) => switch (service) {
    _Service.sea => copy.local('Sea freight', 'الشحن البحري'),
    _Service.air => copy.local('Air freight', 'الشحن الجوي'),
    _Service.road => copy.local('Road transport', 'النقل البري'),
    _Service.customs => copy.local('Customs clearance', 'التخليص الجمركي'),
    _Service.trade => copy.local(
      'Import and export services',
      'خدمات الاستيراد والتصدير',
    ),
    _Service.logistics => copy.local(
      'Logistics and consolidation',
      'الخدمات اللوجستية والتجميع',
    ),
  };

  @override
  Widget build(BuildContext context) => WorkspacePage(
    icon: Icons.local_shipping_outlined,
    title: 'Leopard',
    children: [
      WorkspaceNotice(
        copy: copy,
        message: copy.local(
          'Service availability, company contacts and quotations are pending verification.',
          'توافر الخدمات وبيانات اتصال الشركة وعروض الأسعار بانتظار التحقق.',
        ),
      ),
      AdaptiveGrid(
        children: [
          if (context.read<FreightRepository?>() != null)
            WorkspaceLink(
              icon: Icons.location_searching,
              label: copy.local('Track freight requests', 'متابعة طلبات الشحن'),
              onTap: () => QuoteWorkspace.track(context, copy, workspace),
            ),
          WorkspaceLink(
            icon: Icons.request_quote_outlined,
            label: copy.local('Freight quotation draft', 'مسودة طلب سعر الشحن'),
            onTap: () => openWorkspace(
              context,
              QuoteWorkspace(
                copy: copy,
                workspace: workspace,
                leopardService: 'logistics',
              ),
            ),
          ),
          if (!kReleaseMode || context.read<TradeExplorerRepository?>() != null)
            WorkspaceLink(
              icon: Icons.grass,
              label: copy.local('Forage Platform', 'منصة الأعلاف'),
              onTap: () => openWorkspace(
                context,
                _FeedWorkspace(copy: copy, workspace: workspace),
              ),
            ),
          WorkspaceLink(
            icon: Icons.handshake_outlined,
            label: commercialTypeLabel(copy, CommercialType.opportunity),
            onTap: () => openWorkspace(
              context,
              CommercialBoard(
                copy: copy,
                workspace: workspace,
                initialType: CommercialType.opportunity,
              ),
            ),
          ),
        ],
      ),
      ContentPanel(
        title: copy.local(
          'Freight and customs services',
          'خدمات الشحن والجمارك',
        ),
        children: [
          AdaptiveGrid(
            children: [
              for (final service in _Service.values)
                WorkspaceCard(
                  title: _service(service),
                  icon: _serviceIcon(service),
                  onTap: () => _open(context, service),
                ),
            ],
          ),
        ],
      ),
    ],
  );

  IconData _serviceIcon(_Service service) => switch (service) {
    _Service.sea => Icons.directions_boat_outlined,
    _Service.air => Icons.flight_outlined,
    _Service.road => Icons.local_shipping_outlined,
    _Service.customs => Icons.fact_check_outlined,
    _Service.trade => Icons.public,
    _Service.logistics => Icons.inventory_2_outlined,
  };

  void _open(BuildContext context, _Service service) => openWorkspace(
    context,
    WorkspacePage(
      icon: _serviceIcon(service),
      title: _service(service),
      children: [
        WorkspaceNotice(copy: copy),
        ContentPanel(
          children: [
            LabelValue(copy.local('Availability', 'التوفر'), copy.unavailable),
            Text(
              copy.local(
                'Prepare the route, cargo, timing and any service-specific documents for review.',
                'جهّز المسار والبضاعة والتوقيت وأي وثائق خاصة بالخدمة للمراجعة.',
              ),
            ),
          ],
        ),
        Builder(
          builder: (context) => WorkspaceLink(
            label: copy.local(
              'Prepare quotation draft',
              'جهّز مسودة طلب السعر',
            ),
            onTap: () => openWorkspace(
              context,
              QuoteWorkspace(
                copy: copy,
                workspace: workspace,
                leopardService: service.name,
                mode: switch (service) {
                  _Service.sea => FreightMode.sea,
                  _Service.air => FreightMode.air,
                  _Service.road => FreightMode.road,
                  _ => null,
                },
              ),
            ),
          ),
        ),
      ],
    ),
  );
}

class _FeedCubit extends Cubit<_Feed?> {
  _FeedCubit() : super(null);
  void product(_Feed selected) => emit(selected);
}

class _FeedWorkspace extends StatelessWidget {
  const _FeedWorkspace({required this.copy, required this.workspace});
  final AppCopy copy;
  final LocalWorkspace workspace;

  String label(_Feed product) => switch (product) {
    _Feed.alfalfa => copy.local('Alfalfa', 'البرسيم'),
    _Feed.maize => copy.local('Corn (maize)', 'الذرة'),
    _Feed.soybeanMeal => copy.local('Soybean meal', 'كسب الصويا'),
  };

  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (_) => _FeedCubit(),
    child: BlocBuilder<_FeedCubit, _Feed?>(
      builder: (context, state) => WorkspacePage(
        icon: Icons.grass_outlined,
        title: copy.local('Feed Hub', 'منصة الأعلاف'),
        children: [
          AdaptiveGrid(
            children: [
              for (final product in _Feed.values)
                Semantics(
                  selected: state == product,
                  child: WorkspaceCard(
                    title: label(product),
                    icon: switch (product) {
                      _Feed.alfalfa => Icons.grass_outlined,
                      _Feed.maize => Icons.agriculture_outlined,
                      _Feed.soybeanMeal => Icons.eco_outlined,
                    },
                    onTap: () => context.read<_FeedCubit>().product(product),
                  ),
                ),
            ],
          ),
          if (state case final selected?) ...[
            if (context.read<TradeExplorerRepository?>() != null)
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final flow in TradeFlow.values)
                    OutlinedButton(
                      onPressed: () => openWorkspace(
                        context,
                        GlobalTradeExplorer(
                          copy: copy,
                          flow: flow,
                          forage: selected.name,
                        ),
                      ),
                      child: Text(
                        flow == TradeFlow.import
                            ? copy.local(
                                'Verified importing countries',
                                'دول الاستيراد الموثقة',
                              )
                            : copy.local(
                                'Verified exporting countries',
                                'دول التصدير الموثقة',
                              ),
                      ),
                    ),
                ],
              ),
            ContentPanel(
              title: label(selected),
              children: [
                for (final title in [
                  copy.local(
                    'Moisture, protein and fibre',
                    'الرطوبة والبروتين والألياف',
                  ),
                  copy.local('Packaging and quantity', 'التعبئة والكمية'),
                  copy.local('Inspection and availability', 'الفحص والتوفر'),
                ])
                  LabelValue(title, copy.unavailable),
              ],
            ),
            _FeedParticipants(copy: copy, product: selected),
            WorkspaceLink(
              label: copy.local(
                'Use product name in freight draft',
                'استخدم اسم المنتج في مسودة الشحن',
              ),
              onTap: () async {
                final confirmed = await showDialog<bool>(
                  context: context,
                  builder: (dialog) => AlertDialog(
                    title: Text(
                      copy.local(
                        'Copy product name to the local draft?',
                        'نسخ اسم المنتج إلى المسودة المحلية؟',
                      ),
                    ),
                    content: Text(
                      copy.local(
                        'This replaces the cargo description in your local draft.',
                        'يستبدل هذا الإجراء وصف البضاعة في مسودتك المحلية.',
                      ),
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(dialog, false),
                        child: Text(copy.local('Cancel', 'إلغاء')),
                      ),
                      FilledButton(
                        onPressed: () => Navigator.pop(dialog, true),
                        child: Text(copy.local('Copy name', 'انسخ الاسم')),
                      ),
                    ],
                  ),
                );
                if (context.mounted && confirmed == true) {
                  final draft = workspace.state.quote;
                  workspace.saveQuote(
                    QuoteDraft(
                      mode: draft?.mode,
                      services: draft?.services ?? {},
                      packages: draft?.packages ?? [],
                      fields: {
                        ...?draft?.fields,
                        QuoteField.cargo: label(selected),
                      },
                    ),
                  );
                  await openWorkspace(
                    context,
                    QuoteWorkspace(
                      copy: copy,
                      workspace: workspace,
                      leopardService: 'feed',
                    ),
                  );
                }
              },
            ),
          ],
        ],
      ),
    ),
  );
}

class _FeedParticipants extends StatelessWidget {
  const _FeedParticipants({required this.copy, required this.product});
  final AppCopy copy;
  final _Feed product;

  @override
  Widget build(BuildContext context) {
    final titles = [
      copy.local('Suppliers', 'الموردون'),
      copy.local('Buyers', 'المشترون'),
    ];
    Widget panel(int index) {
      final canBrowse = context.read<TradeExplorerRepository?>() != null;
      final buyer = index == 1;
      return ContentPanel(
        title: titles[index],
        children: [
          if (canBrowse)
            WorkspaceLink(
              label: buyer
                  ? copy.local('Browse buyer markets', 'تصفح أسواق المشترين')
                  : copy.local(
                      'Browse supplier markets',
                      'تصفح أسواق الموردين',
                    ),
              onTap: () => openWorkspace(
                context,
                GlobalTradeExplorer(
                  copy: copy,
                  flow: buyer ? TradeFlow.import : TradeFlow.export,
                  forage: product.name,
                  initialCompanyRole: buyer ? 'importer' : 'supplier',
                ),
              ),
            )
          else
            Text(copy.unavailable),
        ],
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >=
            MediaQuery.textScalerOf(context).scale(580)) {
          return AdaptiveGrid(
            children: [for (final item in titles.indexed) panel(item.$1)],
          );
        }
        return DefaultTabController(
          length: titles.length,
          child: Builder(
            builder: (context) {
              final tabs = DefaultTabController.of(context);
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TabBar(
                    isScrollable: true,
                    tabs: [for (final title in titles) Tab(child: Text(title))],
                  ),
                  AnimatedBuilder(
                    animation: tabs,
                    builder: (context, _) => panel(tabs.index),
                  ),
                ],
              );
            },
          ),
        );
      },
    );
  }
}
