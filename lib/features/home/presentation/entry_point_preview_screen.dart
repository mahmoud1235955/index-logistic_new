import 'package:flutter/material.dart';

import '../../../core/localization/app_copy.dart';
import '../../../core/widgets/adaptive_content.dart';
import '../../directory/domain/directory_repository.dart';
import '../../directory/domain/trade_explorer_repository.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../core/widgets/index_button.dart';
import '../../directory/domain/company.dart';
import '../../journeys/domain/commercial_models.dart';
import '../../journeys/domain/local_workspace.dart';
import '../../journeys/presentation/commercial_board.dart';
import '../../journeys/presentation/directory_workspace.dart';
import '../../journeys/presentation/jobs_workspace.dart';
import '../../journeys/presentation/global_trade_explorer.dart';
import '../../journeys/presentation/leopard_workspace.dart';
import '../../journeys/presentation/quote_workspace.dart';
import '../../journeys/presentation/workspace_widgets.dart';
import '../../trade/domain/shipment.dart';
import '../../trade/presentation/trade_copy.dart';
import '../../trade/presentation/trade_screen.dart';
import '../domain/home_entry_point.dart';
import '../domain/sector.dart';

class EntryPointPreviewScreen extends StatelessWidget {
  const EntryPointPreviewScreen({
    super.key,
    required this.entryPoint,
    required this.copy,
    required this.onExploreSectors,
    this.workspace,
    this.sectors = const [],
    this.companies = const [],
  });

  final HomeEntryPoint entryPoint;
  final AppCopy copy;
  final VoidCallback onExploreSectors;
  final LocalWorkspace? workspace;
  final List<Sector> sectors;
  final List<Company> companies;

  @override
  Widget build(BuildContext context) {
    final exporter = entryPoint == HomeEntryPoint.exporter;
    final commercial = exporter || entryPoint == HomeEntryPoint.importer;
    final local = context.read<DirectoryRepository?>() == null;
    final title = commercial
        ? copy.journeyTitle(exporter: exporter)
        : copy.entryPointTitle(entryPoint);
    return Scaffold(
      appBar: AppBar(),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                WorkspaceHeader(
                  title: title,
                  description: local
                      ? copy.entryPointDescription(entryPoint)
                      : copy.entryPointSummary(entryPoint),
                  icon: switch (entryPoint) {
                    HomeEntryPoint.importer => Icons.move_to_inbox_outlined,
                    HomeEntryPoint.exporter => Icons.outbox_outlined,
                    HomeEntryPoint.vehicles => Icons.directions_car_outlined,
                    HomeEntryPoint.jobs => Icons.work_outline,
                    HomeEntryPoint.community => Icons.groups_outlined,
                    HomeEntryPoint.leopard => Icons.local_shipping_outlined,
                  },
                ),
                const SizedBox(height: 16),
                if (commercial && workspace != null)
                  ContentPanel(
                    title: exporter
                        ? copy.local(
                            'Explore export markets',
                            'استكشف أسواق التصدير',
                          )
                        : copy.local('Find a supplier', 'ابحث عن مورد'),
                    children: [
                      Text(
                        exporter
                            ? copy.local(
                                'Sector → Product → Target market → Results',
                                'القطاع ← المنتج ← السوق المستهدف ← النتائج',
                              )
                            : copy.local(
                                'Sector → Product → Supply country → Results',
                                'القطاع ← المنتج ← بلد التوريد ← النتائج',
                              ),
                      ),
                      const SizedBox(height: 8),
                      WorkspaceLink(
                        key: const ValueKey('commercial-discovery-entry'),
                        label: copy.local(
                          'Discover products and companies',
                          'اكتشف المنتجات والشركات',
                        ),
                        onTap: () => openWorkspace(
                          context,
                          DirectoryWorkspace(
                            copy: copy,
                            workspace: workspace!,
                            sectors: sectors,
                            companies: companies,
                            exporter: exporter,
                            companyCategory: exporter ? 'CAT-01' : 'CAT-02',
                          ),
                        ),
                      ),
                    ],
                  ),
                const SizedBox(height: 12),
                if (commercial) ...[
                  TradeExplorerLinks(
                    copy: copy,
                    flow: exporter ? TradeFlow.export : TradeFlow.import,
                  ),
                  IndexButton(
                    key: const ValueKey('home-journey-trade'),
                    label: TradeCopy(copy).title,
                    icon: Icons.calculate_outlined,
                    onPressed: () => openTrade(
                      context,
                      copy,
                      entryPoint == HomeEntryPoint.importer
                          ? TradeMode.landed
                          : TradeMode.export,
                    ),
                  ),
                  const SizedBox(height: 16),
                ],
                if (local)
                  WorkspaceNotice(copy: copy, message: copy.entryPointSubtitle),
                TextButton.icon(
                  onPressed: onExploreSectors,
                  icon: const Icon(Icons.category_outlined),
                  label: Text(copy.exploreSectors),
                ),
                if (entryPoint == HomeEntryPoint.jobs) ...[
                  const SizedBox(height: 16),
                  WorkspaceLink(
                    label: copy.local(
                      'Browse jobs and professional services',
                      'تصفح الوظائف والخدمات المهنية',
                    ),
                    onTap: () =>
                        openWorkspace(context, JobsWorkspace(copy: copy)),
                  ),
                ],
                if (entryPoint == HomeEntryPoint.leopard &&
                    workspace != null) ...[
                  const SizedBox(height: 16),
                  WorkspaceLink(
                    key: const ValueKey('leopard-workspace-entry'),
                    label: copy.local(
                      'Open Leopard service preview',
                      'افتح معاينة خدمات ليوبارد',
                    ),
                    onTap: () => openWorkspace(
                      context,
                      LeopardWorkspace(copy: copy, workspace: workspace!),
                    ),
                  ),
                ],
                if (workspace != null &&
                    (entryPoint == HomeEntryPoint.importer ||
                        entryPoint == HomeEntryPoint.exporter)) ...[
                  const SizedBox(height: 16),
                  const SizedBox(height: 8),
                  for (final type in [
                    CommercialType.buying,
                    CommercialType.opportunity,
                  ])
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: WorkspaceLink(
                        label: commercialTypeLabel(copy, type),
                        onTap: () => openWorkspace(
                          context,
                          CommercialBoard(
                            copy: copy,
                            workspace: workspace!,
                            initialType: type,
                          ),
                        ),
                      ),
                    ),
                  WorkspaceLink(
                    label: copy.local(
                      'Freight quotation draft',
                      'مسودة طلب سعر الشحن',
                    ),
                    onTap: () => openWorkspace(
                      context,
                      QuoteWorkspace(copy: copy, workspace: workspace!),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
