// 由shared/booking-policy.json生成；运行 npm run policy:sync 同步，请勿手工编辑。
module.exports = {
  "bookingDays": 7,
  "maxAdvanceDays": 6,
  "selfCancellationLeadHours": 5,
  "punishment": {
    "minDays": 7,
    "maxDays": 180
  },
  "manager": {
    "name": "曹闯老师",
    "qq": "28061535"
  },
  "autoReviewMinLeadMinutes": 15,
  "batchBufferMinutes": 1,
  "manualReviewCutoffMinutes": 30
};
