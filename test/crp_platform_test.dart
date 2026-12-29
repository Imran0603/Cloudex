import 'dart:convert';
import 'package:cloudex/models/crp_models.dart';
import 'package:cloudex/screens/crp_dashboard_screen.dart';
import 'package:cloudex/services/crp_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  MockClient buildMockCrpClient() {
    http.Response utf8Json(Object data, [int status = 200]) => http.Response(
          jsonEncode(data),
          status,
          headers: const {'content-type': 'application/json; charset=utf-8'},
        );

    return MockClient((req) async {
      final path = req.url.path;
      if (req.method == 'GET' && path == '/api/crp/providers') {
        return utf8Json({
            'ok': true,
            'maxCloudflareAccounts': 10,
            'containersPolicy': {'freeTierAvailable': false},
            'clusterSummary': {
              'cloudflarePool': {
                'activeAccounts': 10,
                'totalDailyNeuronsLimit': 100000,
                'totalDailyNeuronsUsed': 2500,
                'totalDailyNeuronsRemaining': 97500,
              },
              'computeCluster': {
                'activeDockerHosts': 2,
                'virtualCores': 8.0,
                'totalRamMb': 16384,
              },
            },
            'providers': [
              {
                'id': 'prv_cf_1',
                'name': 'CF-Free-Account-1',
                'provider_type': 'cloudflare_account',
                'plan_tier': 'free',
                'enabled': 1,
                'free_tier_only': 1,
                'health_status': 'healthy',
                'credentialHint': '••••9a2b',
                'account': {
                  'id': 'acc_1',
                  'cf_account_id': 'cf1234567890',
                  'account_label': 'CF-Free-Account-1',
                  'plan_name': 'Workers Free',
                  'workers_paid_enabled': 0,
                  'containers_eligible': 0,
                  'd1_eligible': 1,
                  'workers_ai_eligible': 1,
                  'account_status': 'active',
                },
                'resources': [
                  {
                    'id': 'res_1',
                    'provider_id': 'prv_cf_1',
                    'category': 'ai_inference',
                    'unit': 'neurons',
                    'capacity_total': 10000,
                    'capacity_available': 9850,
                    'supports_general_gpu': 0,
                    'capability_notes': 'Workers AI Neurons (not GPU)',
                  },
                ],
                'quotas': [
                  {
                    'id': 'qta_1',
                    'provider_id': 'prv_cf_1',
                    'provider_name': 'CF-Free-Account-1',
                    'resource_category': 'ai_inference',
                    'quota_limit': 10000,
                    'used_amount': 150,
                    'reserved_amount': 0,
                    'unit': 'neurons',
                    'hard_stop': 1,
                  },
                ],
              },
              {
                'id': 'prv_dk_1',
                'name': 'Local Docker Host',
                'provider_type': 'docker_host',
                'endpoint_url': 'http://localhost:7890',
                'plan_tier': 'local',
                'enabled': 1,
                'free_tier_only': 1,
                'health_status': 'healthy',
                'resources': [],
                'quotas': [],
              },
            ],
          });
      }

      if (req.method == 'GET' && path == '/api/crp/docker/images') {
        return utf8Json({
            'ok': true,
            'images': [
              {
                'id': 'img_python',
                'workloadKey': 'python',
                'displayName': 'Python 3.12 Data & Script Runner',
                'imageRef': 'python:3.12.8-slim',
                'defaultCpuMillicores': 1000,
                'defaultRamMb': 512,
                'nonRootUid': '65534:65534',
              },
            ],
          });
      }

      if (req.method == 'GET' && path == '/api/crp/docker/containers') {
        return utf8Json({
            'ok': true,
            'containers': [
              {
                'id': 'c12345678901',
                'providerId': 'prv_dk_1',
                'providerName': 'Local Docker Host',
                'name': 'crp-py-worker',
                'image': 'python:3.12.8-slim',
                'state': 'running',
                'cpuUsagePct': 4.2,
                'ramUsageMb': 64.5,
              },
            ],
          });
      }

      if (req.method == 'GET' && path == '/api/crp/jobs') {
        return utf8Json({
            'ok': true,
            'jobs': [
              {
                'id': 'job_1',
                'job_type': 'AI_INFERENCE',
                'input_ref': 'Summarize CRP status',
                'assigned_provider_id': 'prv_cf_1',
                'provider_name': 'CF-Free-Account-1',
                'execution_status': 'completed',
                'progress': 1.0,
                'error_info': '',
                'created_at': 1700000000000,
              },
            ],
          });
      }

      if (req.method == 'GET' && path == '/api/crp/analytics') {
        return utf8Json({
            'ok': true,
            'quotas': [
              {
                'id': 'qta_1',
                'provider_id': 'prv_cf_1',
                'provider_name': 'CF-Free-Account-1',
                'resource_category': 'ai_inference',
                'quota_limit': 10000,
                'used_amount': 150,
                'reserved_amount': 0,
                'unit': 'neurons',
              },
            ],
          });
      }

      if (req.method == 'GET' && path == '/api/crp/audit-logs') {
        return utf8Json({
            'ok': true,
            'logs': [
              {
                'id': 'aud_1',
                'actor_id': 'BYTEX-1000',
                'action': 'provider.connect',
                'target_type': 'cloudflare_account',
                'target_id': 'prv_cf_1',
                'outcome': 'success',
                'created_at': 1700000000000,
              },
            ],
          });
      }

      if (req.method == 'POST' && path == '/api/crp/jobs') {
        final body = jsonDecode(req.body) as Map<String, dynamic>;
        return utf8Json({
          'ok': true,
          'job': {
            'id': 'job_dist_1',
            'job_type': body['jobType'],
            'input_ref': body['inputRef'],
            'assigned_provider_id': 'prv_dk_1',
            'execution_status': 'completed',
            'progress': 1.0,
            'error_info': '',
            'created_at': 1700000001000,
          },
          'shards': [
            if (body['distributed'] == true && body['resolutions'] is List)
              for (final r in (body['resolutions'] as List))
                {'label': 'video-$r', 'ok': true},
          ],
        }, 201);
      }

      if (req.method == 'POST' && path == '/api/crp/providers/connect') {
        final body = jsonDecode(req.body) as Map<String, dynamic>;
        if (body['providerType'] == 'cloudflare_containers' &&
            body['approvePaidDeployment'] != true) {
          return utf8Json({
              'ok': false,
              'error': 'Free-First Policy blocks paid Cloudflare Containers without approval.',
            }, 403);
        }
        return utf8Json({'ok': true, 'providerId': 'prv_new'}, 201);
      }

      return utf8Json({'ok': false, 'error': 'Unhandled route'}, 404);
    });
  }

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('CrpService loads providers safely without exposing raw tokens & blocks unapproved paid containers', () async {
    final service = CrpService(client: buildMockCrpClient());
    await service.refreshDashboard();

    expect(service.errorMessage, isNull);
    expect(service.providers.length, 2);
    expect(service.cloudflareAccounts.length, 1);
    expect(service.cloudflareAccounts.first.credentialHint, '••••9a2b');
    expect(service.dockerHosts.length, 1);
    expect(service.containers.first.name, 'crp-py-worker');
    expect(service.jobs.first.executionStatus, 'completed');
    expect(service.orchestratedDailyNeuronsLimit, 100000);
    expect(service.orchestratedDailyNeuronsRemaining, 97500);
    expect(service.virtualCpuCores, 8.0);
    expect(service.virtualRamMb, 16384);
    expect(CrpJob.allJobTypes.length, 8);

    final distJob = await service.submitJob(
      jobType: 'VIDEO_TRANSCODING',
      inputRef: 'https://cloudex.bytex.work/sample.mp4',
      distributed: true,
      resolutions: const ['1080p', '720p', '480p', '360p'],
    );
    expect(distJob.id, 'job_dist_1');
    expect(distJob.executionStatus, 'completed');

    expect(
      () => service.connectCloudflareContainersAdapter(
        name: 'CF-Paid',
        approvePaidDeployment: false,
      ),
      throwsA(isA<Exception>()),
    );
  });

  testWidgets('CrpDashboardScreen renders cleanly across Dark & Light viewports and tabs',
      (tester) async {
    final service = CrpService(client: buildMockCrpClient());

    await tester.binding.setSurfaceSize(const Size(1280, 800));
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        home: CrpDashboardScreen(service: service),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('CloudeX Resource Pool (CRP)'), findsOneWidget);
    expect(find.text('Orchestrated Multi-Account & Virtual CPU Cluster'), findsOneWidget);
    expect(find.text('Free-First & Fixed Quota Policy Active'), findsOneWidget);

    await tester.tap(find.text('Cloudflare'));
    await tester.pumpAndSettle();
    expect(find.text('CF-Free-Account-1'), findsOneWidget);

    await tester.tap(find.text('Docker'));
    await tester.pumpAndSettle();
    expect(find.text('crp-py-worker'), findsOneWidget);

    await tester.tap(find.text('Jobs'));
    await tester.pumpAndSettle();
    expect(find.text('AI_INFERENCE'), findsOneWidget);

    await tester.tap(find.text('Analytics'));
    await tester.pumpAndSettle();
    expect(find.textContaining('SECURITY AUDIT LOG'), findsOneWidget);

    // Responsive mobile Light Mode verification
    await tester.binding.setSurfaceSize(const Size(390, 844));
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.light(),
        home: CrpDashboardScreen(service: service),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('CloudeX Resource Pool (CRP)'), findsOneWidget);
  });
}
