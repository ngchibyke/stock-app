import 'dart:convert';

// Smile ID's screens are built on Flutter's own Material library.
// ignore: deprecated_member_use
import 'package:flutter/material.dart' as flutter_material;
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
// The interface is what the capture swaps to hide the location.
// ignore: unnecessary_import
import 'package:geolocator_platform_interface/geolocator_platform_interface.dart';
import 'package:market/features/sell/identity/selfie_capture.dart';
import 'package:market/features/sell/identity/smile_selfie_capture.dart';
import 'package:market/features/sell/sell_models.dart';
import 'package:material_ui/material_ui.dart';
import 'package:usesmileid/usesmileid.dart';

const _sdk = IdentitySdk(
  partnerId: '2000',
  idType: 'NIN_V2',
  country: 'NG',
  sandbox: true,
);

/// A token shaped as Smile ID's SDK reads it: with [bound], the `payload` claim
/// holds what our server sent when it asked for the token.
String _token({bool bound = true}) {
  String part(Object o) =>
      base64Url.encode(utf8.encode(jsonEncode(o))).replaceAll('=', '');
  return [
    part({'alg': 'HS256'}),
    part({
      if (bound)
        'payload': {
          'given_names': 'pii_a',
          'last_name': 'pii_b',
          'country': 'NG',
          'id_type': 'NIN_V2',
          'id_number': 'pii_c',
          'consent': {
            'granted': true,
            'granted_at': '2026-12-03T09:00:00Z',
            'notice_language': 'en',
            'notice_privacy_policy_url': 'https://example.test/privacy',
          },
        },
    }),
    'sig',
  ].join('.');
}

FlowBuildResult _build(String token, [IdentitySdk sdk = _sdk]) {
  final smile = UseSmileIDFlowBuilder();
  configureSmileFlow(smile, token: token, sdk: sdk, onResult: (_) {});
  // The SDK's own check of a configuration, which its widget runs on mount.
  // ignore: invalid_use_of_internal_member
  return smile.build();
}

class _GrantedLocation extends GeolocatorPlatform {
  @override
  Future<LocationPermission> checkPermission() async =>
      LocationPermission.whileInUse;
}

const _success = UseSmileIDSuccess<JobSubmissionResponse>(
  JobSubmissionResponse(
    jobId: 'j',
    userId: 'u',
    status: 'submitted',
    message: 'ok',
  ),
);

/// Opens [capture] from a button on a page and returns the pending results.
Future<List<SelfieResult>> _open(
  WidgetTester tester,
  SelfieCapture capture, {
  IdentitySdk? sdk = _sdk,
  String? token,
}) async {
  final results = <SelfieResult>[];
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () async => results.add(
              await capture.capture(
                context,
                IdentityStart(
                  attemptId: 'a',
                  sessionToken: token ?? _token(),
                  sdk: sdk,
                ),
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return results;
}

/// A stand-in for the SDK's screens: buttons that end the flow the way the SDK
/// does, reporting the result first and then popping its own route.
SmileSelfieCapture _fakeFlow() => SmileSelfieCapture(
  flow: (token, sdk, onResult) => Builder(
    builder: (context) {
      void end(UseSmileIDResult<JobSubmissionResponse> r, {bool pop = true}) {
        onResult(r);
        if (pop) Navigator.of(context).pop();
      }

      // The SDK's screens are built on Flutter's own Material widgets.
      return flutter_material.Scaffold(
        appBar: flutter_material.AppBar(
          leading: const flutter_material.BackButton(),
        ),
        body: Column(
          children: [
            TextButton(onPressed: () => end(_success), child: const Text('ok')),
            TextButton(
              onPressed: () => end(const UseSmileIDCancelled()),
              child: const Text('cancel'),
            ),
            TextButton(
              onPressed: () => end(UseSmileIDFailure(Exception('x'))),
              child: const Text('fail'),
            ),
            TextButton(
              onPressed: () =>
                  end(UseSmileIDFailure(Exception('x')), pop: false),
              child: const Text('fail-stay'),
            ),
          ],
        ),
      );
    },
  ),
);

void main() {
  group('configureSmileFlow', () {
    test('sends_a_biometric_kyc_job_without_the_nin_on_the_phone', () {
      final result = _build(_token());
      final c = (result as FlowBuildResultSuccess).configuration;
      expect(c.jobType, JobType.biometricKyc);
      expect(c.biometricKYCParams!.idNumber, isEmpty);
      expect(c.biometricKYCParams!.idType, 'NIN_V2');
      expect(c.biometricKYCParams!.country, 'NG');
      expect(c.userDetails, isNull);
      expect(c.consentInformation, isNull);
      expect(c.networkConfiguration!.partnerConfig.partnerId, '2000');
      expect(c.networkConfiguration!.partnerConfig.useSandbox, isTrue);
      expect(c.networkConfiguration!.token, _token());
    });

    test('follows_the_server_on_sandbox_or_live', () {
      const live = IdentitySdk(
        partnerId: '2000',
        idType: 'NIN_V2',
        country: 'NG',
        sandbox: false,
      );
      final c =
          (_build(_token(), live) as FlowBuildResultSuccess).configuration;
      expect(c.networkConfiguration!.partnerConfig.useSandbox, isFalse);
    });

    test('turns_off_what_would_keep_or_send_extra_data', () {
      final c = (_build(_token()) as FlowBuildResultSuccess).configuration;
      expect(c.enableCrashReporting, isFalse);
      expect(c.allowScreenCapture, isFalse);
      expect(c.allowOfflineMode, isFalse);
      expect(c.skipApiSubmission, isFalse);
      expect(c.enableDebugMode, isFalse);
      expect(c.networkConfiguration!.loggingEnabled, isFalse);
      expect(c.networkConfiguration!.cacheEnabled, isFalse);
    });

    test('a_token_that_does_not_carry_the_nin_cannot_run', () {
      expect(_build(_token(bound: false)), isA<FlowBuildResultInvalid>());
    });
  });

  group('SmileSelfieCapture', () {
    testWidgets('a_submitted_job_is_done', (tester) async {
      final results = await _open(tester, _fakeFlow());
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('ok'));
      await tester.pumpAndSettle();
      expect(results, [SelfieResult.done]);
      expect(find.text('open'), findsOneWidget);
    });

    testWidgets('leaving_the_flow_is_cancelled', (tester) async {
      final results = await _open(tester, _fakeFlow());
      await tester.tap(find.text('cancel'));
      await tester.pumpAndSettle();
      expect(results, [SelfieResult.cancelled]);
    });

    testWidgets('the_system_back_before_any_result_is_cancelled', (
      tester,
    ) async {
      final results = await _open(tester, _fakeFlow());
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(results, [SelfieResult.cancelled]);
    });

    testWidgets('an_error_is_failed_and_only_the_flow_closes', (tester) async {
      final results = await _open(tester, _fakeFlow());
      await tester.tap(find.text('fail'));
      await tester.pumpAndSettle();
      expect(results, [SelfieResult.failed]);
      expect(find.text('open'), findsOneWidget);
    });

    testWidgets('a_flow_that_does_not_close_itself_is_closed', (tester) async {
      final results = await _open(tester, _fakeFlow());
      await tester.tap(find.text('fail-stay'));
      await tester.pumpAndSettle();
      expect(results, [SelfieResult.failed]);
      expect(find.text('open'), findsOneWidget);
    });

    testWidgets('the_real_sdk_refusing_a_token_ends_as_failed', (tester) async {
      final results = await _open(
        tester,
        const SmileSelfieCapture(),
        token: _token(bound: false),
      );
      expect(results, [SelfieResult.failed]);
      expect(find.text('open'), findsOneWidget);
    });

    testWidgets('without_sdk_settings_nothing_opens', (tester) async {
      final results = await _open(tester, _fakeFlow(), sdk: null);
      expect(results, [SelfieResult.failed]);
      expect(find.text('ok'), findsNothing);
    });

    testWidgets('nothing_opens_on_a_platform_the_sdk_does_not_support', (
      tester,
    ) async {
      final results = await _open(tester, _fakeFlow());
      expect(results, [SelfieResult.failed]);
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

    testWidgets('the_sdk_cannot_read_the_location_during_the_capture', (
      tester,
    ) async {
      final before = GeolocatorPlatform.instance;
      final granted = _GrantedLocation();
      GeolocatorPlatform.instance = granted;
      addTearDown(() => GeolocatorPlatform.instance = before);

      await _open(tester, _fakeFlow());
      expect(await Geolocator.checkPermission(), LocationPermission.denied);
      expect(await Geolocator.getLastKnownPosition(), isNull);

      await tester.tap(find.text('ok'));
      await tester.pumpAndSettle();
      expect(GeolocatorPlatform.instance, same(granted));
    });
  });
}
