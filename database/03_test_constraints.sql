/* =====================================================================
   03_test_constraints.sql - Kiểm thử ràng buộc CSDL v3
   Chạy trong một transaction và ROLLBACK ở cuối nên không làm bẩn dữ liệu.
   Kết quả: mỗi phép thử một dòng PASS/FAIL, cuối cùng là tổng kết.
   ===================================================================== */
SET QUOTED_IDENTIFIER ON;
SET ANSI_NULLS ON;
SET NOCOUNT ON;
USE [AttendanceManagementDB_65131638];
GO

DECLARE @r TABLE (id INT IDENTITY(1,1), test NVARCHAR(200), passed BIT);
DECLARE @ok BIT;
DECLARE @restore_xact_abort BIT = CASE WHEN (@@OPTIONS & 16384) = 16384 THEN 1 ELSE 0 END;

-- Các lỗi ràng buộc dự kiến phải cho phép tiếp tục trong cùng giao dịch.
SET XACT_ABORT OFF;

BEGIN TRAN;

-- T01: không có khóa ngoại nào
INSERT @r(test, passed)
SELECT N'T01 Không có FOREIGN KEY nào trong CSDL',
       CASE WHEN (SELECT COUNT(*) FROM sys.foreign_keys) = 0 THEN 1 ELSE 0 END;

-- T02: mọi bảng người dùng đều có đủ 5 trường log
INSERT @r(test, passed)
SELECT N'T02 Mọi bảng có đủ 5 trường log (deleted, created_*, updated_*)',
       CASE WHEN NOT EXISTS (
            SELECT 1 FROM sys.tables t
            WHERE t.is_ms_shipped = 0
              AND (SELECT COUNT(*) FROM sys.columns c
                   WHERE c.object_id = t.object_id
                     AND c.name IN ('deleted','created_date','created_user','updated_date','updated_user')) <> 5
       ) THEN 1 ELSE 0 END;

-- T03: số bảng đúng 16
INSERT @r(test, passed)
SELECT N'T03 CSDL có đúng 16 bảng',
       CASE WHEN (SELECT COUNT(*) FROM sys.tables WHERE is_ms_shipped = 0) = 16 THEN 1 ELSE 0 END;

-- T04: giá trị mặc định của 5 trường log
INSERT dbo.roles (role_code, role_name) VALUES (N'T_DEF', N'Thử mặc định');
INSERT @r(test, passed)
SELECT N'T04 Mặc định: deleted=0, created_user=0, ngày giờ tự điền',
       CASE WHEN deleted = 0 AND created_user = 0 AND updated_user = 0
             AND created_date IS NOT NULL AND updated_date IS NOT NULL THEN 1 ELSE 0 END
FROM dbo.roles WHERE role_code = N'T_DEF';

-- T05: trùng mã khi đang hiệu lực bị chặn (filtered unique index)
SET @ok = 0;
BEGIN TRY INSERT dbo.roles (role_code, role_name) VALUES (N'T_DEF', N'Trùng'); END TRY
BEGIN CATCH SET @ok = 1; END CATCH
INSERT @r VALUES (N'T05 Chặn trùng mã khi bản ghi còn hiệu lực', @ok);

-- T06: sau khi xóa mềm, mã được dùng lại
UPDATE dbo.roles SET deleted = 1 WHERE role_code = N'T_DEF';
SET @ok = 1;
BEGIN TRY INSERT dbo.roles (role_code, role_name) VALUES (N'T_DEF', N'Dùng lại'); END TRY
BEGIN CATCH SET @ok = 0; END CATCH
INSERT @r VALUES (N'T06 Dùng lại mã sau khi xóa mềm', @ok);

-- T07: không có FK nên tham chiếu "mồ côi" vẫn ghi được (đúng yêu cầu DB.docx)
SET @ok = 1;
BEGIN TRY INSERT dbo.notifications (employee_id, title, content) VALUES (999999, N'Thử', N'Thử'); END TRY
BEGIN CATCH SET @ok = 0; END CATCH
INSERT @r VALUES (N'T07 Không ép khóa ngoại (employee_id không tồn tại vẫn ghi được)', @ok);

-- T08: trạng thái đơn không hợp lệ bị chặn
SET @ok = 0;
BEGIN TRY
    INSERT dbo.requests (request_code, employee_id, request_type_id, from_date, to_date, reason, status)
    VALUES (N'T-REQ-1', 1, 1, '2030-01-01', '2030-01-01', N'x', 'Xyz');
END TRY BEGIN CATCH SET @ok = 1; END CATCH
INSERT @r VALUES (N'T08 Chặn trạng thái đơn ngoài Pending/Approved/Rejected/Cancelled', @ok);

-- T09: ngày kết thúc nhỏ hơn ngày bắt đầu bị chặn
SET @ok = 0;
BEGIN TRY
    INSERT dbo.requests (request_code, employee_id, request_type_id, from_date, to_date, reason)
    VALUES (N'T-REQ-2', 1, 1, '2030-01-05', '2030-01-01', N'x');
END TRY BEGIN CATCH SET @ok = 1; END CATCH
INSERT @r VALUES (N'T09 Chặn đơn có to_date < from_date', @ok);

-- T10: vĩ độ ngoài phạm vi bị chặn
SET @ok = 0;
BEGIN TRY
    INSERT dbo.work_locations (location_name, latitude, longitude, radius_m, qr_secret)
    VALUES (N'T-LOC', 100, 106, 50, N'x');
END TRY BEGIN CATCH SET @ok = 1; END CATCH
INSERT @r VALUES (N'T10 Chặn vĩ độ ngoài [-90, 90]', @ok);

-- T11: bán kính không dương bị chặn
SET @ok = 0;
BEGIN TRY
    INSERT dbo.work_locations (location_name, latitude, longitude, radius_m, qr_secret)
    VALUES (N'T-LOC2', 10, 106, 0, N'x');
END TRY BEGIN CATCH SET @ok = 1; END CATCH
INSERT @r VALUES (N'T11 Chặn bán kính <= 0', @ok);

-- T12: loại chấm công sai bị chặn
SET @ok = 0;
BEGIN TRY
    INSERT dbo.attendance_logs (employee_id, check_type, check_time, method, status)
    VALUES (1, 'XX', SYSUTCDATETIME(), 'GPS', 'OnTime');
END TRY BEGIN CATCH SET @ok = 1; END CATCH
INSERT @r VALUES (N'T12 Chặn check_type ngoài IN/OUT', @ok);

-- T13: ca có giờ kết thúc không sau giờ bắt đầu bị chặn
SET @ok = 0;
BEGIN TRY
    INSERT dbo.shifts (shift_code, shift_name, start_time, end_time) VALUES (N'T-SH', N'x', '17:00', '08:00');
END TRY BEGIN CATCH SET @ok = 1; END CATCH
INSERT @r VALUES (N'T13 Chặn ca có end_time <= start_time', @ok);

-- T14: phân ca trùng (cùng nhân viên, ca, ngày) bị chặn
INSERT dbo.shift_assignments (employee_id, shift_id, work_location_id, work_date) VALUES (900001, 900001, 900001, '2030-01-01');
SET @ok = 0;
BEGIN TRY
    INSERT dbo.shift_assignments (employee_id, shift_id, work_location_id, work_date) VALUES (900001, 900001, 900001, '2030-01-01');
END TRY BEGIN CATCH SET @ok = 1; END CATCH
INSERT @r VALUES (N'T14 Chặn phân ca trùng nhân viên/ca/ngày', @ok);

-- T15: quỹ phép trùng (nhân viên, năm) bị chặn
INSERT dbo.leave_balances (employee_id, balance_year, total_days) VALUES (900001, 2030, 12);
SET @ok = 0;
BEGIN TRY
    INSERT dbo.leave_balances (employee_id, balance_year, total_days) VALUES (900001, 2030, 12);
END TRY BEGIN CATCH SET @ok = 1; END CATCH
INSERT @r VALUES (N'T15 Chặn trùng quỹ phép theo nhân viên/năm', @ok);

-- T16: nền tảng thiết bị sai bị chặn
SET @ok = 0;
BEGIN TRY
    INSERT dbo.device_tokens (employee_id, fcm_token, platform) VALUES (1, N'tok', 'Web');
END TRY BEGIN CATCH SET @ok = 1; END CATCH
INSERT @r VALUES (N'T16 Chặn platform ngoài Android/iOS', @ok);

-- T17: tháng bảng công ngoài 1..12 bị chặn
SET @ok = 0;
BEGIN TRY
    INSERT dbo.monthly_timesheets (employee_id, period_year, period_month) VALUES (1, 2030, 13);
END TRY BEGIN CATCH SET @ok = 1; END CATCH
INSERT @r VALUES (N'T17 Chặn period_month ngoài [1, 12]', @ok);

-- T18: quỹ phép đang hiệu lực không được dùng vượt tổng số ngày
SET @ok = 0;
BEGIN TRY
    UPDATE dbo.leave_balances
    SET used_days = total_days + 0.5
    WHERE employee_id = 900001 AND balance_year = 2030 AND deleted = 0;
END TRY
BEGIN CATCH
    IF ERROR_NUMBER() = 547 AND CHARINDEX(N'CK_leave_balances_active_capacity', ERROR_MESSAGE()) > 0
        SET @ok = 1;
END CATCH
INSERT @r VALUES (N'T18 Chặn quỹ phép đang hiệu lực dùng vượt tổng số ngày', @ok);

ROLLBACK TRAN;
IF @restore_xact_abort = 1 SET XACT_ABORT ON;

SELECT test AS phep_thu, CASE WHEN passed = 1 THEN 'PASS' ELSE 'FAIL' END AS ket_qua FROM @r ORDER BY id;
SELECT CONCAT(SUM(CAST(passed AS INT)), '/', COUNT(*), ' phép thử PASS') AS tong_ket FROM @r;
GO
