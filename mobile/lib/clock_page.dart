import 'dart:async';

import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import 'attendance_api.dart';
import 'attendance_format.dart';
import 'attendance_location_map.dart';

class ClockPage extends StatefulWidget {
  const ClockPage({super.key, required this.session});

  final AttendanceSession session;

  @override
  State<ClockPage> createState() => _ClockPageState();
}

class _ClockPageState extends State<ClockPage> {
  static const _primarySlate = Color(0xFF465B84);
  static const _softIceTint = Color(0xFFEBF1F8);
  static const _textDark = Color(0xFF1F2D46);
  static const _textMuted = Color(0xFF64748B);
  static const _borderColor = Color(0xFFE2E8F0);
  static const _warningBg = Color(0xFFFEF3C7);
  static const _warningText = Color(0xFFB45309);
  static const _successBg = Color(0xFFDCFCE7);
  static const _successText = Color(0xFF15803D);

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
                  (shift) => !shift.isOnLeave && shift.checkIn != null && shift.checkOut == null,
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
      setState(
        () => _error = error is ApiFailure ? _attendanceError(error) : fallback,
      );
    }
  }

  String _attendanceError(ApiFailure error) {
    if (error.status != 422) return error.message;
    final match = RegExp(
      r'^Bạn đang ngoài vùng chấm công \((\d+) m, bán kính \d+ m\)\.$',
    ).firstMatch(error.message);
    final distance = double.tryParse(match?.group(1) ?? '');
    if (distance == null) return error.message;
    return 'Ngoài vùng chấm công · Cách điểm ${formatAttendanceDistance(distance)}.';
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
    if (shift.isOnLeave || shift.checkOut != null) return null;
    if (shift.checkIn != null) return PunchType.checkOut;
    return shift.checkInOpen ? PunchType.checkIn : null;
  }

  String _shiftHours(AttendanceShift shift) =>
      '${shift.start.substring(0, 5)} – ${shift.end.substring(0, 5)}';

  String _punchText(String label, AttendancePunch punch) =>
      '$label ${formatVietnamTime(punch.checkTime)} · ${attendanceStatusLabel(punch)}';

  Widget _panel(Widget child) => Container(
    padding: EdgeInsets.all(MediaQuery.sizeOf(context).width < 380 ? 12 : 16),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: _borderColor),
    ),
    child: child,
  );

  Widget _shiftPanel(AttendanceShift shift) {
    final shifts = _today!.shifts;
    final statusPunch = shift.checkOut ?? shift.checkIn;
    final statusLabel = statusPunch == null
        ? ''
        : attendanceStatusLabel(statusPunch).toLowerCase();
    final isIssue = statusLabel.contains('muộn') || statusLabel.contains('sớm');

    return _panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: shifts.length == 1
                    ? Text(
                        shift.name,
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          color: _textDark,
                        ),
                      )
                    : DropdownButton<int>(
                        value: shift.id,
                        isExpanded: true,
                        underline: const SizedBox.shrink(),
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: _textDark,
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
              ),
              if (shifts.length == 1) ...[
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: _softIceTint,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    _shiftHours(shift),
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: _primarySlate,
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Padding(
                padding: EdgeInsets.only(top: 1),
                child: Icon(
                  Icons.place_outlined,
                  size: 18,
                  color: AttendanceLocationMap.siteColor,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      shift.location,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: _textDark,
                      ),
                    ),
                    if (shift.address case final String address
                        when address.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        address,
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: _textMuted,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          if (shift.checkIn != null || shift.checkOut != null) ...[
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: isIssue ? _warningBg : _successBg,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (shift.checkIn case final AttendancePunch punch)
                    Text(
                      _punchText('Vào', punch),
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: isIssue ? _warningText : _successText,
                      ),
                    ),
                  if (shift.checkOut case final AttendancePunch punch) ...[
                    if (shift.checkIn != null) const SizedBox(height: 4),
                    Text(
                      _punchText('Ra', punch),
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: isIssue ? _warningText : _successText,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ] else if (shift.isOnLeave) ...[
            const SizedBox(height: 10),
            const Text('Nghỉ phép đã duyệt', style: TextStyle(color: _textMuted)),
          ] else if (!shift.checkInOpen) ...[
            const SizedBox(height: 10),
            const Text(
              'Ca đã kết thúc và chưa có lượt vào.',
              style: TextStyle(fontSize: 13, color: _textMuted),
            ),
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
    final statusColor = distance == null
        ? _textDark
        : isInside
        ? AttendanceLocationMap.siteColor
        : theme.colorScheme.error;
    final statusIcon = distance == null
        ? Icons.info_outline
        : isInside
        ? Icons.check_circle_outline
        : Icons.error_outline;

    return _panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            children: [
              const Text(
                'Vị trí chấm công',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: _textDark,
                ),
              ),
              TextButton.icon(
                onPressed: _busy ? null : () => _measure(shift),
                style: TextButton.styleFrom(
                  foregroundColor: _primarySlate,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
                icon: const Icon(Icons.my_location, size: 18),
                label: Text(
                  position == null ? 'Lấy vị trí' : 'Lấy lại vị trí',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: AttendanceLocationMap(
              key: ValueKey((shift.id, _mapRevision)),
              site: site,
              radiusMeters: radius,
              device: device,
              distanceMeters: distance,
            ),
          ),
          const SizedBox(height: 12),
          Semantics(
            liveRegion: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 1),
                      child: Icon(statusIcon, size: 16, color: statusColor),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            status,
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                              color: statusColor,
                            ),
                          ),
                          if (distance != null)
                            Text(
                              'Cách điểm ${formatAttendanceDistance(distance)}',
                              style: const TextStyle(
                                fontSize: 12.5,
                                color: _textMuted,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
                if (position != null) ...[
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 14,
                    runSpacing: 4,
                    children: [
                      _legend(
                        Icons.location_on,
                        AttendanceLocationMap.siteColor,
                        'Điểm chấm công',
                      ),
                      _legend(
                        Icons.circle,
                        AttendanceLocationMap.deviceColor,
                        'Vị trí của bạn',
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    position.accuracy.isFinite && position.accuracy > 0
                        ? 'GPS lúc ${formatVietnamTime(position.timestamp)} · Sai số khoảng ${formatAttendanceDistance(position.accuracy)}'
                        : 'GPS lúc ${formatVietnamTime(position.timestamp)}',
                    style: const TextStyle(fontSize: 12, color: _textMuted),
                  ),
                ],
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
      Icon(icon, color: color, size: 13),
      const SizedBox(width: 4),
      Text(label, style: const TextStyle(fontSize: 12, color: _textMuted)),
    ],
  );

  Widget? _actionBar(AttendanceShift? shift) {
    final action = shift == null ? null : _nextPunch(shift);
    if (action == null && _progress == null && _error == null) return null;

    final theme = Theme.of(context);
    return DecoratedBox(
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: _borderColor)),
      ),
      child: SafeArea(
        top: false,
        minimum: const EdgeInsets.fromLTRB(16, 12, 16, 14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_progress case final String message) ...[
              Semantics(
                liveRegion: true,
                child: Text(
                  message,
                  style: const TextStyle(fontSize: 13, color: _textDark),
                ),
              ),
              const SizedBox(height: 6),
              const LinearProgressIndicator(
                color: _primarySlate,
                backgroundColor: _softIceTint,
              ),
              const SizedBox(height: 10),
            ],
            if (_error case final String message)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    message,
                    style: TextStyle(
                      fontSize: 13,
                      color: theme.colorScheme.error,
                    ),
                  ),
                ),
              ),
            if (shift != null && action != null)
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: _primarySlate,
                  foregroundColor: Colors.white,
                  minimumSize: const Size.fromHeight(50),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                onPressed: _busy ? null : () => _measure(shift, type: action),
                child: Text(
                  action == PunchType.checkIn
                      ? 'Chấm công vào'
                      : 'Chấm công ra',
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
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
    final inset = MediaQuery.sizeOf(context).width < 380 ? 12.0 : 16.0;
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        scrolledUnderElevation: 0.5,
        foregroundColor: _textDark,
        title: const Text(
          'Chấm công',
          style: TextStyle(color: _textDark, fontWeight: FontWeight.w700),
        ),
        actions: [
          IconButton(
            tooltip: 'Tải lại',
            onPressed: _busy ? null : _load,
            icon: const Icon(Icons.refresh, color: _primarySlate),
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
            padding: EdgeInsets.fromLTRB(inset, 12, inset, 20),
            children: [
              if (_loading) ...[
                const LinearProgressIndicator(
                  color: _primarySlate,
                  backgroundColor: _softIceTint,
                ),
                const SizedBox(height: 10),
              ],
              if (today != null) ...[
                Text(
                  'Hôm nay · ${today.date.split('-').reversed.join('/')}',
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: _textMuted,
                  ),
                ),
                const SizedBox(height: 12),
                if (shift == null)
                  _panel(
                    const Text(
                      'Hôm nay bạn không có ca được phân.',
                      style: TextStyle(color: _textMuted),
                    ),
                  )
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
