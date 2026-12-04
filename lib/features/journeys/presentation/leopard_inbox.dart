import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/localization/app_copy.dart';
import '../../../core/widgets/adaptive_content.dart';
import '../domain/freight_repository.dart';
import 'freight_cubit.dart';
import 'freight_tracker.dart';
import 'workspace_widgets.dart';

class LeopardInbox extends StatelessWidget {
  const LeopardInbox({super.key, required this.copy});
  final AppCopy copy;
  static const _path = 'leopard/admin/requests';

  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (context) =>
        FreightCubit(context.read<FreightRepository>())..load(_path),
    child: BlocBuilder<FreightCubit, FreightState>(
      builder: (context, state) {
        final cubit = context.read<FreightCubit>();
        final rows = (state.data['data'] as List?)?.cast<FreightRecord>() ?? [];
        return WorkspacePage(
          icon: Icons.inbox_outlined,
          title: copy.local('Leopard requests', 'طلبات ليوبارد'),
          children: [
            ...freightFeedback(copy, state, () => cubit.load(_path)),
            if (!state.busy && state.error == null && rows.isEmpty)
              Text(
                copy.local(
                  'No consented requests to review.',
                  'لا توجد طلبات بموافقة العملاء للمراجعة.',
                ),
              ),
            for (final row in rows)
              ContentPanel(
                title: freightStatus(copy, row['status']),
                children: [
                  Text(row['id'] as String),
                  if (row['payload'] case final FreightRecord payload)
                    for (final entry in decodeFreightDraft(
                      payload,
                    ).fields.values)
                      if (entry.isNotEmpty) Text(entry),
                  if (row['status'] != 'closed')
                    Wrap(
                      spacing: 8,
                      children: [
                        for (final status in [
                          'reviewing',
                          'informationRequested',
                          'closed',
                        ])
                          if (status != row['status'])
                            OutlinedButton(
                              onPressed: state.busy
                                  ? null
                                  : () => cubit.write(
                                      '$_path/${row['id']}/status',
                                      {
                                        'revision': row['revision'],
                                        'status': status,
                                      },
                                      reload: _path,
                                    ),
                              child: Text(freightStatus(copy, status)),
                            ),
                      ],
                    ),
                ],
              ),
            if (state.data['nextCursor'] case final String cursor)
              TextButton(
                onPressed: state.busy
                    ? null
                    : () => cubit.load('$_path?after=$cursor'),
                child: Text(copy.local('Next page', 'الصفحة التالية')),
              ),
            TextButton(
              onPressed: state.busy ? null : () => cubit.load(_path),
              child: Text(copy.local('Refresh requests', 'تحديث الطلبات')),
            ),
          ],
        );
      },
    ),
  );
}
