# 接口约定

本地 `POST /api`：`{ "action": "...", "payload": {} }`，请求头 `Authorization: Bearer <本地令牌>`。云端 `wx.cloud.callFunction({name:'api',data:{action,payload}})`，身份只取微信可信上下文。

成功：`{ok:true,data:...}`；失败：`{ok:false,error:{code,message}}`。本地按类别返回 400/401/403/404/409/500，云函数使用同样业务错误对象。内部错误不把数据库连接串返回客户端。

| action | payload | 访问/结果 |
|---|---|---|
| me | 无 | 本人资料、isAdmin、本人身份审核历史、serverNow |
| feedback.submit | category: usage/reservation/suggestion/other, content, requestId | 已登录用户；内容1—1000字，保存本人反馈，相同请求幂等，不接受客户端指定归属 |
| feedback.mine | 无 | 当前会话本人反馈、处理状态与管理员回复，不返回其他人的记录 |
| admin.feedback | status?: pending/replied | 授权负责人；反馈待办与已回复列表 |
| admin.replyFeedback | id, reply | 授权负责人；1—1000字回复，记录处理人和时间；重复处理拒绝 |
| identity.submit | name, studentNo, identityType, phone | 未提交/已拒绝账号，创建待核验资料；不提升权限 |
| rooms.list | date | 已核验师生；五房间和脱敏 occupied |
| rooms.detail | roomId, date | 已核验师生；指定房间资料和占用 |
| reservation.create | roomId, date, start, end, responsibleTeacher, borrowerName, purpose, attendees, phone, notes?, requestId, acceptSwap?, purposeType? | 负责老师与借用人各1—50字必填；权威申请人取会话。教师：approved（仅与已确认预约冲突）。学生（2026-12-16 自动审核）：须同时满足开始≥提交+15分钟 且 下一批(每15分钟整点)+1分钟缓冲≤开始，否则 400 并告知最早可约时间；**purposeType 声明为主（2026-12-17）**：class_meeting(班会,10)/academic_meeting(学术会议,10)/league_meeting(团学会议,8)/homework_film(作业拍摄,5)→auto_pending（不占房，可重叠共存，返回 estimatedBatchAt；声明与文本无任何信号词时返回 spotCheck=true 并记审计 declare-mismatch，不阻塞）；other/未知→manual_pending；缺省走关键词规则兜底（班会/作业拍摄关键词识别，含糊/多义/范围外→manual_pending，须至少提前30分钟，failReason 给出转人工原因）；acceptSwap=true 时原选房间已有已确认冲突也可提交，否则 409 |
| reservation.mine | status?, date? | 本人预约筛选 |
| reservation.detail | id | 仅本人普通详情，ID 猜测不能越权 |
| reservation.cancel | id | 本人申请：pending/auto_pending/manual_pending 可随时撤回（取消类型 self）；approved 须距开始至少5小时（含边界），不足返回 CANCELLATION_CUTOFF |
| reservation.checkin | id, photo, latitude, longitude | 仅本人已通过预约；须在开始后15分钟内；photo 为 data:image/(png\|jpeg\|webp);base64 数据地址（≤2,000,000字符）；latitude/longitude 为 GCJ-02 坐标，距会议室基准点≤200米；重复签到 CHECKIN_DONE |
| reservation.checkinPhoto | id | 仅本人或授权负责人；返回 `{photo}` 数据地址，未签到返回 NOT_FOUND |
| admin.cancelReservation | id, reason | 独立授权管理员取消有效预约；原因1—200字，取消、通知、审计同一事务，不受5小时限制 |
| admin.dashboard | 无 | 授权负责人；预约/身份待办和总记录数 |
| admin.reservations | roomId?, date?, status?, applicant? | 负责人；按房、日、状态（含 auto_pending/manual_pending/unassigned/timely_missed）、姓名/学工号筛选 |
| admin.reservationDetail | id | 负责人；必要联系信息、用途及处理记录 |
| admin.reviewReservation | id, action?: approve/reject/assign/supplement（兼容 decision）,
roomId?, reason? | 负责人；仅处理 manual_pending（兼容存量 pending），距开始≤30分钟返回 STATE。approve/reject 同原规则（只与已确认预约判冲突）；assign 指定其他会议室并批准（校验容量/停用/冲突）；supplement 记录补充要求并通知（申请保持待人工审核，学生补充后重新识别）|
| reservation.supplement | id, purpose | 仅本人 manual_pending；重新识别理由：可识别的回 auto_pending 等待下一批，否则继续 manual_pending 并更新原因 |
| admin.batchRun（REST：POST /api/admin/reservations/batches/run） | deadlineAt? | 负责人手动触发指定/当前 15 分钟批次；同一批次幂等，重复触发返回既有记录 |
| admin.batches（REST：GET /api/admin/reservations/batches?limit=） | — | 负责人查看最近批次记录（状态/求解状态/成功数/失败原因）|
| admin.identities | status? | 负责人；身份审核列表及资料快照 |
| admin.reviewIdentity | id, decision, reason? | 负责人；通过后赋经核验师生身份，拒绝原因必填 |
| admin.rooms | 无 | 授权负责人；会议室资料、停用/解除记录、操作者 |
| admin.roomCreate | id, number, capacity, location, equipment, open?, photo?, photoNote? | 授权负责人；新增会议室，编号和名称不能重复，容量为1—10000的整数；photo 可为内置路径（≤500字）或小程序选择本地图片后提交的 data:image/(png\|jpeg\|webp);base64 数据地址（解码后≤600KB） |
| admin.roomUpdate | roomId, number, capacity, location, equipment, open?, photo?, photoNote? | 授权负责人；修改会议室资料，容量不能小于已有有效预约人数 |
| admin.roomDelete | roomId | 授权负责人；删除无预约和停用历史的会议室 |
| admin.roomBlockPreview | roomId, startDate, endDate, start, end, reason | 返回受影响有效预约与previewVersion |
| admin.roomBlockCreate | 上述字段, previewVersion, requestId | 版本变化须重预览；事务创建停用、取消预约、通知与审计 |
| admin.roomBlockRelease | id, reason | 解除停用；不恢复已取消预约 |
| notification.mine | 无 | 本人停用取消及管理员取消的站内通知 |
| notification.readReservation | id | 仅本人可将该预约所有未读通知标记已读；重复调用返回readCount=0 |
| notification.read | id | 仅本人可标记已读 |

本地另提供 `GET /health` 显示数据库驱动和开发模式；`POST /dev/login {account}` 只在回环开发服务启用，返回随机会话令牌。不存在客户端授予管理员权限接口。

预约字段：用途1—200字，备注≤500字，预计人数正整数且不超过房间固定容量；五房资料以Pixso为准。日期YYYY-MM-DD、时间HH:mm，仅允许服务器北京时间含今天7个日期且开始晚于当前时刻；第8天及之后返回BOOKING_WINDOW并提示联系曹闯老师（QQ28061535）。me接口同时提供bookingWindow.first/last和管理员公开联系信息。手机号只检查大陆11位格式。requestId为8—100字符，用户作用域唯一，相同内容返回原预约；同键异内容返回IDEMPOTENCY_MISMATCH，取消后不重建。

`me.reminders` 返回仅本人的 `bookingDates`（日期→待确认/成功记录数）和 `unreadCount`。通知覆盖审核通过、拒绝、待审核到点失效及管理员/停用取消。审核和通知在同一数据库事务内保存；公开日程不返回他人通知。已读由预约人查看成功结果或详情后显式提交；管理员查看他人记录不会清除其未读状态。

占用条对象只有 `{start,end,label}`，有效预约为“已占用”，停用安排为“停用”；不返回预约ID、申请人姓名、电话、用途或待确认/成功的区别，停用原因仅管理员及受影响预约本人可查。查询不预留时段。

签到与时段释放：预约开始后15分钟内可签到，须同时满足「现场拍照」与「定位在会议室200米内」，两者缺一不可。定位使用 GCJ-02（与 `wx.getLocation({type:'gcj02'})` 一致），会议室基准点写在 `rooms.latitude/longitude`，未配置坐标的房间跳过距离校验并在日志告警。超过15分钟未签到，记录状态转为 `no_show`（文案「未签到释放」），该时段立即释放给他人；状态在预约列表、详情、房间日程、新建预约四个入口都会先行落库，因此冲突判定读到的是释放后的真实状态。已签到但仍在进行中的记录，`status` 仍为 approved，`statusText` 返回「已签到」。

主要错误码：VALIDATION、IDENTITY_REQUIRED、FORBIDDEN、UNAUTHENTICATED、NOT_FOUND、TIME_RANGE、PAST_TIME、CAPACITY、CONFLICT、STATE、IDENTITY_CONFLICT、IDEMPOTENCY_MISMATCH、CHECKIN_WINDOW、CHECKIN_DONE、CHECKIN_DISTANCE、PHOTO_SIZE。页面显示错误并提供刷新/重试；审批冲突须刷新最新状态。

## 预约状态（2026-12-16 自动审核）

`auto_pending` 待自动审核 → `approved` 预约成功 / `unassigned` 未分配 / `timely_missed` 未能及时分配；
`manual_pending` 待人工审核 → `approved` / `rejected` / `timely_missed`（开始前30分钟未处理自动转）；
`pending` 仅存量兼容（迁移后不再产生）。占房只认 `approved`；取消、超时未签到（no_show）与既有规则不变。
换房结果：`roomId` 为实际分配房间，`originalRoomId` 为原选房间，`swapped=true` 时密码按实际房间展示。

## 日程三态

`rooms.list`/`rooms.detail` 的 `occupied` 条目 `label` 取值：`已占用`（approved）、`待审核`（有待审核申请，不占房可继续提交）、`停用`。
公共日程只含起止与标签，不泄露申请人信息。设备要求筛选本期不支持（候选房间只按容量与时段判断）。

VO 新增字段（2026-12-17）：`declaredType`（用户声明的用途类别）、`spotCheck`（声明与文本不一致，需抽查，管理端展示）。
