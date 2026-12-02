import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:surplus_share/core/permission/app_role.dart';
import 'package:surplus_share/core/shared/widgets/app_bottom_sheet_scaffold.dart';
import 'package:surplus_share/features/kyc/presentation/widgets/select_kyc_role_sheet.dart';
import 'package:surplus_share/features/kyc/presentation/widgets/submit_kyc_sheet.dart';

Widget _buildRouterHost(Widget home) {
  final router = GoRouter(
    routes: [GoRoute(path: '/', builder: (_, _) => home)],
  );
  return ProviderScope(child: MaterialApp.router(routerConfig: router));
}

void main() {
  group('2-Step KYC Role Selection & Role-Specific Forms', () {
    testWidgets('SelectKycRoleSheet returns selected AppRole via context.pop', (
      tester,
    ) async {
      AppRole? picked;
      await tester.pumpWidget(
        _buildRouterHost(
          Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () async {
                  picked = await showAppBottomSheet<AppRole>(
                    context: context,
                    builder: (_) => const SelectKycRoleSheet(),
                  );
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      expect(find.text('Pilih Peran Verifikasi'), findsOneWidget);
      expect(
        find.byKey(const Key('kyc_role_option_verifiedRecipient')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('kyc_role_option_donorPartner')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('kyc_role_option_volunteer')),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const Key('kyc_role_option_donorPartner')));
      await tester.pumpAndSettle();

      expect(picked, AppRole.donorPartner);
    });

    testWidgets(
      'SubmitKycSheet for verifiedRecipient shows recipient categories only '
      'and no role selector',
      (tester) async {
        await tester.pumpWidget(
          _buildRouterHost(
            const Scaffold(
              body: SubmitKycSheet(requestedRole: AppRole.verifiedRecipient),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Verifikasi Penerima Donasi'), findsOneWidget);
        expect(find.text('Peran yang Diajukan'), findsNothing);
        expect(find.text('Panti Asuhan'), findsOneWidget);
        expect(find.text('Yayasan Sosial'), findsOneWidget);
        expect(find.text('Relawan Distribusi'), findsNothing);
        expect(find.text('Nama Panti / Yayasan'), findsOneWidget);
        expect(find.text('Akta / SK Legalitas Yayasan'), findsOneWidget);
      },
    );

    testWidgets(
      'SubmitKycSheet for donorPartner hides category chips and uses partner '
      'labels without role selector',
      (tester) async {
        await tester.pumpWidget(
          _buildRouterHost(
            const Scaffold(
              body: SubmitKycSheet(requestedRole: AppRole.donorPartner),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Verifikasi Mitra Donor'), findsOneWidget);
        expect(find.text('Peran yang Diajukan'), findsNothing);
        expect(find.text('Panti Asuhan'), findsNothing);
        expect(find.text('Nama Usaha / Restoran / Toko'), findsOneWidget);
        expect(find.text('NIB / SIUP / Legalitas Usaha'), findsOneWidget);
        expect(find.text('KTP Pemilik / Penanggung Jawab'), findsOneWidget);
      },
    );

    testWidgets(
      'SubmitKycSheet for volunteer hides category chips and uses volunteer '
      'labels without role selector',
      (tester) async {
        await tester.pumpWidget(
          _buildRouterHost(
            const Scaffold(
              body: SubmitKycSheet(requestedRole: AppRole.volunteer),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Verifikasi Relawan Distribusi'), findsOneWidget);
        expect(find.text('Peran yang Diajukan'), findsNothing);
        expect(find.text('Panti Asuhan'), findsNothing);
        expect(find.text('Nama Komunitas / Tim Relawan'), findsOneWidget);
        expect(find.text('Surat Keterangan RT/RW/Komunitas'), findsOneWidget);
        expect(find.text('KTP Relawan'), findsOneWidget);
      },
    );
  });
}
