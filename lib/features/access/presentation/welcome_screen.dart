import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../app/cubit/app_cubit.dart';
import '../../../app/cubit/app_state.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/port_surface.dart';
import '../domain/access_flow.dart';
import '../domain/auth_repository.dart';
import 'access_brand.dart';
import 'access_copy.dart';
import 'auth_preview_screen.dart';

class WelcomeScreen extends StatelessWidget {
  const WelcomeScreen({super.key});

  @override
  Widget build(BuildContext context) => BlocBuilder<AppCubit, AppState>(
    builder: (context, appState) {
      final copy = AccessCopy(appState.language);
      return Scaffold(
        backgroundColor: AppTokens.navyDeep,
        body: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final wide = constraints.maxWidth >= 800;
              final content = ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 480),
                child: Padding(
                  padding: EdgeInsets.all(wide ? 32 : 20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: TextButton.icon(
                          onPressed: context.read<AppCubit>().toggleLanguage,
                          style: TextButton.styleFrom(
                            foregroundColor: AppTokens.white,
                            backgroundColor: AppTokens.navy,
                          ),
                          icon: const Icon(Icons.language),
                          label: Text(copy.languageLabel),
                        ),
                      ),
                      SizedBox(height: wide ? 16 : 10),
                      if (!wide) const AccessBrand(inverse: true),
                      const SizedBox(height: 16),
                      Text(
                        copy.welcome,
                        style: Theme.of(context).textTheme.headlineMedium
                            ?.copyWith(
                              color: AppTokens.white,
                              fontSize: wide ? 38 : 28,
                              height: 1.18,
                            ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        copy.welcomeBody,
                        style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                          color: AppTokens.onNavy,
                        ),
                      ),
                      if (!wide) ...[
                        const SizedBox(height: 18),
                        PortSurface(
                          asset: 'assets/images/multimodal-logistics.jpg',
                          radius: const BorderRadius.all(
                            Radius.circular(AppTokens.radiusMd),
                          ),
                          alignment: Alignment(.35, .55),
                          child: SizedBox(
                            height: (constraints.maxHeight * .25)
                                .clamp(146.0, 218.0)
                                .toDouble(),
                          ),
                        ),
                      ],
                      SizedBox(height: wide ? 22 : 14),
                      Semantics(
                        button: true,
                        label: copy.continueGuest,
                        child: SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                            key: const ValueKey('continue-as-guest'),
                            style: FilledButton.styleFrom(
                              backgroundColor: AppTokens.green,
                              foregroundColor: AppTokens.white,
                              minimumSize: const Size(48, 52),
                            ),
                            onPressed: () => Navigator.of(
                              context,
                            ).pushNamedAndRemoveUntil('/home', (_) => false),
                            icon: const Icon(Icons.arrow_forward_rounded),
                            label: Text(copy.continueGuest),
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        copy.guestNote,
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: AppTokens.onNavy,
                        ),
                      ),
                      const SizedBox(height: 16),
                      OutlinedButton(
                        onPressed: () => _openAuth(context, AccessStep.signIn),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: AppTokens.white,
                          side: const BorderSide(color: AppTokens.onNavy),
                          minimumSize: const Size(48, 48),
                        ),
                        child: Text(copy.signIn),
                      ),
                      const SizedBox(height: 6),
                      TextButton(
                        onPressed: () => _openAuth(context, AccessStep.signUp),
                        style: TextButton.styleFrom(
                          foregroundColor: AppTokens.white,
                        ),
                        child: Text(copy.signUp),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        context.read<AuthRepository?>() == null
                            ? copy.localOnly
                            : copy.text(
                                'Local preview · test email only',
                                'معاينة محلية · بريد تجريبي فقط',
                              ),
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: AppTokens.onNavy,
                        ),
                      ),
                    ],
                  ),
                ),
              );
              if (wide) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: const PortSurface(
                        asset: 'assets/images/multimodal-logistics.jpg',
                        alignment: Alignment(.35, 0),
                        scrim: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.center,
                          colors: [AppTokens.photoScrim, Colors.transparent],
                        ),
                        child: Padding(
                          padding: EdgeInsets.all(40),
                          child: Align(
                            alignment: AlignmentDirectional.topStart,
                            child: AccessBrand(inverse: true),
                          ),
                        ),
                      ),
                    ),
                    Expanded(
                      child: Center(
                        child: SingleChildScrollView(child: content),
                      ),
                    ),
                  ],
                );
              }
              return Align(
                alignment: Alignment.topCenter,
                child: SingleChildScrollView(child: content),
              );
            },
          ),
        ),
      );
    },
  );

  void _openAuth(BuildContext context, AccessStep step) =>
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => AuthPreviewScreen(initialStep: step),
        ),
      );
}
