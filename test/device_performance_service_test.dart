import 'package:cloudex/services/device_performance_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('DevicePerformanceService.evaluateProfile', () {
    test('Low-RAM flagship (4 GB RAM + Adreno 650 + 2.84 GHz) keeps HIGH GPU visuals while safely capping RAM cache', () {
      const profile = DeviceHardwareProfile(
        totalRamMb: 4096,
        isLowRamDevice: false,
        cpuCores: 8,
        maxCpuMhz: 2840,
        gpuRenderer: 'Adreno (TM) 650',
      );
      final res = DevicePerformanceService.evaluateProfile(profile);
      expect(res.initialRenderTier, DeviceRenderTier.high);
      expect(res.imageCacheMaxBytes, 38 * 1024 * 1024);
      expect(res.imageCacheMaxCount, 65);
    });

    test('High-RAM budget phone (8 GB RAM + PowerVR GE8320 + 1.8 GHz) uses LITE GPU mode while keeping generous RAM cache', () {
      const profile = DeviceHardwareProfile(
        totalRamMb: 8192,
        isLowRamDevice: false,
        cpuCores: 8,
        maxCpuMhz: 1800,
        gpuRenderer: 'PowerVR Rogue GE8320',
      );
      final res = DevicePerformanceService.evaluateProfile(profile);
      expect(res.initialRenderTier, DeviceRenderTier.lite);
      expect(res.imageCacheMaxBytes, 76 * 1024 * 1024);
      expect(res.imageCacheMaxCount, 120);
    });

    test('Mid-range phone (6 GB RAM + Adreno 619 + 2.2 GHz) uses BALANCED single-pass glass + 52 MB cache', () {
      const profile = DeviceHardwareProfile(
        totalRamMb: 6144,
        isLowRamDevice: false,
        cpuCores: 8,
        maxCpuMhz: 2200,
        gpuRenderer: 'Adreno (TM) 619',
      );
      final res = DevicePerformanceService.evaluateProfile(profile);
      expect(res.initialRenderTier, DeviceRenderTier.balanced);
      expect(res.imageCacheMaxBytes, 52 * 1024 * 1024);
    });

    test('Entry-level Android Go (3 GB RAM + Mali-G52 + isLowRamDevice) uses LITE GPU + strict 26 MB cache', () {
      const profile = DeviceHardwareProfile(
        totalRamMb: 3072,
        isLowRamDevice: true,
        cpuCores: 4,
        maxCpuMhz: 1600,
        gpuRenderer: 'Mali-G52 MC2',
      );
      final res = DevicePerformanceService.evaluateProfile(profile);
      expect(res.initialRenderTier, DeviceRenderTier.lite);
      expect(res.imageCacheMaxBytes, 26 * 1024 * 1024);
      expect(res.maxConcurrentThumbnails, 2);
    });
  });
}
