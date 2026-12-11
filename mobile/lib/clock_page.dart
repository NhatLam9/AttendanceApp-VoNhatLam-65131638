import 'dart:async';

import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import 'attendance_api.dart';
import 'attendance_location_map.dart';

class ClockPage extends StatefulWidget {
  const ClockPage({super.key, required this.session});

  final AttendanceSession session;

  @override
  State<ClockPage> createState() => _ClockPageState();
}

class _ClockPageState extends State<ClockPage> {
  AttendanceToday? _today;
  AttendanceShift? _selected;
  Position? _position;
  int _mapRevision = 0;
  bool _loading = false;
  String? _progress;
  String? _error;

  bool get _busy => _loading || _progress != null;
  bool get _isCurrent => mounted && ModalRoute.of(context)?.isCurrent == true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (_busy) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final today = await widget.session.attendanceToday();
      if (!mounted) return;
      final previousId = _selected?.id;
      setState(() {
        _today = today;
        _selected =
            today.shifts.where((shift) => shift.id == previousId).firstOrNull ??
            today.shifts
                .where(
                  (shift) => shift.checkIn != null && shift.checkOut == null,
                )
                .firstOrNull ??
            today.shifts
                .where((shift) => shift.checkInOpen && shift.checkIn == null)
                .firstOrNull ??
            today.shifts.firstOrNull;
        _position = null;
        _mapRevision++;
      });
    } catch (error) {
      if (mounted) {
        setState(() {
          _today = null;
          _selected = null;
          _position = null;
        });
      }
      _showError(error, 'Không thể tải ca chấm công. Hãy thử lại.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _selectShift(int? id) {
    if (_busy || id == null) return;
    setState(() {
      _selected = _today!.shifts.firstWhere((shift) => shift.id == id);
      _position = null;
      _error = null;
    });
  }

  void _showError(Object error, String fallback) {
    if (!_isCurrent) return;
    if (error is ApiFailure && error.status == 401) {
      Navigator.of(context).pop(true);
    } else {
      setState(() => _error = error is ApiFailure ? error.message : fallback);
    }
  }

  void _setProgress(String? message) {
    if (mounted) setState(() => _progress = message);
  }

  Future<Position> _locate() async {
    _setProgress('Đang kiểm tra quyền vị trí…');
    const permissionCheckTimeout = Duration(seconds: 5);
    const permissionCheckError = ApiFailure(
      'Thiết bị chưa phản hồi khi kiểm tra vị trí. Hãy mở Cài đặt, bật Vị trí và thử lại.',
    );
    final serviceEnabled = await Geolocator.isLocationServiceEnabled().timeout(
      permissionCheckTimeout,
      onTimeout: () => throw permissionCheckError,
    );
    if (!serviceEnabled) {
      throw const ApiFailure('Hãy bật vị trí trên thiết bị rồi thử lại.');
    }
    var permission = await Geolocator.checkPermission().timeout(
      permissionCheckTimeout,
      onTimeout: () => throw permissionCheckError,
    );
    if (permission == LocationPermission.denied) {
      if (!_isCurrent) {
        throw const ApiFailure('Đã đóng màn hình chấm công.');
      }
      _setProgress('Đang chờ bạn cấp quyền vị trí…');
      permission = await Geolocator.requestPermission().timeout(
        const Duration(seconds: 25),
        onTimeout: () => throw const ApiFailure(
          'Chưa nhận được quyền vị trí. Hãy mở Cài đặt ứng dụng và cấp quyền Vị trí khi sử dụng.',
        ),
      );
    }
    if (permission == LocationPermission.deniedForever) {
      throw const ApiFailure(
        'Hãy cấp quyền Vị trí cho ứng dụng trong Cài đặt của thiết bị.',
      );
    }
    if (permission != LocationPermission.whileInUse &&
        permission != LocationPermission.always) {
      throw const ApiFailure('Bạn cần cấp quyền Vị trí để chấm công.');
    }
    if (!_isCurrent) {
      throw const ApiFailure('Đã đóng màn hình chấm công.');
    }
    _setProgress('Đang lấy vị trí GPS…');
    final position = await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.high,
        timeLimit: Duration(seconds: 12),
      ),
    );
    if (position.isMocked) {
      throw const ApiFailure('Vị trí giả lập không được phép chấm công.');
    }
    return position;
  }

  Future<void> _measure(AttendanceShift shift, {PunchType? type}) async {
    if (_busy) return;
    final navigator = Navigator.of(context);
    setState(() {
      _position = null;
      _error = null;
      _progress = 'Đang kiểm tra quyền vị trí…';
    });
    try {
      var position = await _locate();
      if (!_isCurrent) return;
      _showLocation(position);
      if (type == null) return;

      String? qrCode;
      if (_today!.requiresQr) {
        qrCode = await navigator.push<String>(
          MaterialPageRoute(builder: (context) => const _AttendanceScanner()),
        );
        if (!_isCurrent || qrCode == null) return;
        setState(() => _position = null);
        position = await _locate();
        if (!_isCurrent) return;
        _showLocation(position);
      }

      _setProgress('Đang gửi yêu cầu chấm công…');
      final result = await widget.session.punch(
        shift.id,
        type,
        latitude: position.latitude,
        longitude: position.longitude,
        isMocked: position.isMocked,
        qrCode: qrCode,
      );
      if (mounted) {
        setState(() {
          if (type == PunchType.checkIn) {
            shift.checkIn = result;
          } else {
            shift.checkOut = result;
          }
        });
      }
    } on TimeoutException {
      _showError(
        const ApiFailure(
          'Chưa lấy được GPS. Hãy kiểm tra vị trí trên thiết bị rồi thử lại.',
        ),
        '',
      );
    } catch (error) {
      _showError(
        error,
        'Không thể xác định vị trí hoặc gửi yêu cầu. Hãy thử lại.',
      );
    } finally {
      _setProgress(null);
    }
  }

  void _showLocation(Position position) {
    setState(() {
      _position = position;
      _mapRevision++;
    });
  }

  PunchType? _nextPunch(AttendanceShift shift) {
    if (shift.checkOut != null) return null;
    if (shift.checkIn != null) return PunchType.checkOut;
    return shift.checkInOpen ? PunchType.checkIn : null;
  }

  String _shiftHours(AttendanceShift shift) =>
      '${shift.start.substring(0, 5)} – ${shift.end.substring(0, 5)}';

  String _clockTime(DateTime value) {
    final time = value.toUtc().add(const Duration(hours: 7));
    final hour = time.hour.toString().padLeft(2, '0');
    final minute = time.minute.toString().padLeft(2, '0');
    return '$hour:$minute';
  }

  String _punchText(String label, AttendancePunch punch) {
    final status = switch (punch.status) {
      'Late' => 'Đi muộn (${punch.lateMinutes} phút)',
      'EarlyLeave' => 'Về sớm',
      'OnTime' => 'Đúng giờ',
      _ => 'Đã ghi nhận',
    };
    return '$label ${_clockTime(punch.checkTime)} · $status';
  }

  Widget _panel(Widget child) => Card(
    margin: EdgeInsets.zero,
    elevation: 0,
    color: Theme.of(context).colorScheme.surface,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(18),
      side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
    ),
    child: Padding(padding: const EdgeInsets.all(16), child: child),
  );

  Widget _shiftPanel(AttendanceShift shift) {
    final theme = Theme.of(context);
    final shifts = _today!.shifts;
    return _panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (shifts.length == 1)
            Text(shift.name, style: theme.textTheme.titleLarge)
          else
            DropdownButton<int>(
              value: shift.id,
              isExpanded: true,
              underline: const SizedBox.shrink(),
              style: theme.textTheme.titleMedium?.copyWith(
                color: theme.colorScheme.onSurface,
              ),
              onChanged: _busy ? null : _selectShift,
              items: [
                for (final option in shifts)
                  DropdownMenuItem(
                    value: option.id,
                    child: Text(
                      '${option.name} · ${_shiftHours(option)}',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
            ),
          if (shifts.length == 1)
            Text(_shiftHours(shift), style: theme.textTheme.bodyLarge),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(
                Icons.place_outlined,
                color: AttendanceLocationMap.siteColor,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(shift.location, style: theme.textTheme.titleSmall),
                    if (shift.address case final String address
                        when address.isNotEmpty)
                      Text(address, style: theme.textTheme.bodySmall),
                  ],
                ),
              ),
            ],
          ),
          if (shift.checkIn != null || shift.checkOut != null) ...[
            const Divider(height: 24),
            if (shift.checkIn case final AttendancePunch punch)
              Text(_punchText('Vào', punch)),
            if (shift.checkOut case final AttendancePunch punch)
              Text(_punchText('Ra', punch)),
          ] else if (!shift.checkInOpen) ...[
            const SizedBox(height: 12),
            const Text('Ca đã kết thúc và chưa có lượt vào.'),
          ],
        ],
      ),
    );
  }

  Widget _locationPanel(AttendanceShift shift) {
    final theme = Theme.of(context);
    final site = LatLng(shift.locationLatitude, shift.locationLongitude);
    final position = _position;
    final device = position == null
        ? null
        : LatLng(position.latitude, position.longitude);
    final distance = device == null
        ? null
        : attendanceDistanceMeters(site, device);
    final radius = shift.locationRadiusMeters;
    final isInside = distance != null && distance <= radius;
    final status = distance == null
        ? 'Chưa kiểm tra vị trí'
        : isInside
        ? 'Trong vùng chấm công'
        : 'Ngoài vùng chấm công';
    final detail = distance == null
        ? 'Bán kính cho phép $radius m'
        : 'Cách điểm ${distance.round()} m · Bán kính $radius m';
    final statusColor = distance == null
        ? theme.colorScheme.onSurface
        : isInside
        ? AttendanceLocationMap.siteColor
        : theme.colorScheme.error;

    return _panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 2,
            crossAxisAlignment: WrapCrossAlignment.center,
            alignment: WrapAlignment.spaceBetween,
            children: [
              Text('Vị trí chấm công', style: theme.textTheme.titleMedium),
              TextButton.icon(
                onPressed: _busy ? null : () => _measure(shift),
                icon: const Icon(Icons.my_location, size: 18),
                label: Text(position == null ? 'Lấy vị trí' : 'Lấy lại vị trí'),
              ),
            ],
          ),
          const SizedBox(height: 6),
          AttendanceLocationMap(
            key: ValueKey((shift.id, _mapRevision)),
            site: site,
            radiusMeters: radius,
            device: device,
            distanceMeters: distance,
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 14,
            runSpacing: 4,
            children: [
              _legend(
                Icons.location_on,
                AttendanceLocationMap.siteColor,
                'Điểm chấm công',
              ),
              if (position != null)
                _legend(
                  Icons.circle,
                  AttendanceLocationMap.deviceColor,
                  'Vị trí của bạn',
                ),
            ],
          ),
          const Divider(height: 22),
          Semantics(
            liveRegion: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  status,
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: statusColor,
                  ),
                ),
                Text(detail, style: theme.textTheme.bodySmall),
                if (position != null)
                  Text(
                    position.accuracy.isFinite && position.accuracy > 0
                        ? 'GPS lúc ${_clockTime(position.timestamp)} · Sai số khoảng ${position.accuracy.round()} m'
                        : 'GPS lúc ${_clockTime(position.timestamp)}',
                    style: theme.textTheme.bodySmall,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _legend(IconData icon, Color color, String label) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(icon, color: color, size: 14),
      const SizedBox(width: 4),
      Text(label, style: Theme.of(context).textTheme.labelSmall),
    ],
  );

  Widget? _actionBar(AttendanceShift? shift) {
    final action = shift == null ? null : _nextPunch(shift);
    if (action == null && _progress == null && _error == null) return null;

    final theme = Theme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        border: Border(
          top: BorderSide(color: theme.colorScheme.outlineVariant),
        ),
      ),
      child: SafeArea(
        top: false,
        minimum: const EdgeInsets.fromLTRB(16, 10, 16, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_progress case final String message) ...[
              Semantics(liveRegion: true, child: Text(message)),
              const SizedBox(height: 6),
              const LinearProgressIndicator(),
              const SizedBox(height: 8),
            ],
            if (_error case final String message)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    message,
                    style: TextStyle(color: theme.colorScheme.error),
                  ),
                ),
              ),
            if (shift != null && action != null)
              FilledButton(
                style: FilledButton.styleFrom(minimumSize: const Size(0, 52)),
                onPressed: _busy ? null : () => _measure(shift, type: action),
                child: Text(
                  action == PunchType.checkIn
                      ? 'Chấm công vào'
                      : 'Chấm công ra',
                ),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final shift = _selected;
    final today = _today;
    final theme = Theme.of(context);
    return Scaffold(
      backgroundColor: theme.colorScheme.surfaceContainerLow,
      appBar: AppBar(
        title: const Text('Chấm công'),
        actions: [
          IconButton(
            tooltip: 'Tải lại',
            onPressed: _busy ? null : _load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      bottomNavigationBar: _actionBar(shift),
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          onRefresh: _load,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
            children: [
              if (_loading) const LinearProgressIndicator(),
              if (today != null) ...[
                Text(
                  'Hôm nay · ${today.date.split('-').reversed.join('/')}',
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 10),
                if (shift == null)
                  _panel(const Text('Hôm nay bạn không có ca được phân.'))
                else ...[
                  _shiftPanel(shift),
                  const SizedBox(height: 14),
                  _locationPanel(shift),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _AttendanceScanner extends StatefulWidget {
  const _AttendanceScanner();

  @override
  State<_AttendanceScanner> createState() => _AttendanceScannerState();
}

class _AttendanceScannerState extends State<_AttendanceScanner> {
  final _controller = MobileScannerController(formats: [BarcodeFormat.qrCode]);
  bool _returned = false;

  @override
  void dispose() {
    unawaited(_controller.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Quét mã tại điểm chấm công')),
    body: MobileScanner(
      controller: _controller,
      errorBuilder: (context, error) => const Center(
        child: Text('Không mở được camera. Hãy kiểm tra quyền Camera.'),
      ),
      onDetect: (capture) {
        if (_returned ||
            !mounted ||
            ModalRoute.of(context)?.isCurrent != true) {
          return;
        }
        for (final barcode in capture.barcodes) {
          if (barcode.rawValue case final String code when code.isNotEmpty) {
            _returned = true;
            Navigator.of(context).pop(code);
            break;
          }
        }
      },
    ),
  );
}
