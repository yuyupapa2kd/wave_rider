import datetime as dt
import os
import tempfile
import unittest
from unittest import mock
from pathlib import Path
import report

class ReportTest(unittest.TestCase):
    def row(self, time, price, volume):
        return dict(cntr_tm=time, open_pric=str(price), high_pric=str(price), low_pric=str(price), cur_prc=str(price), trde_qty=str(volume))

    def test_cutoff_excludes_future_and_non_regular_sessions(self):
        rows = [self.row(t, 100, 1) for t in ('20260908083000', '20260908090000', '20260908142900', '20260908143000', '20260908160000')]
        result = report.minute_bars(rows, dt.datetime(2026, 9, 8, 14, 30, tzinfo=report.KST))
        self.assertEqual([b['time'].strftime('%H:%M') for b in result], ['09:00', '14:29'])

    def test_vwap_is_volume_weighted_and_resets_daily(self):
        rows = [self.row('20260907090000', 100, 1), self.row('20260907090100', 200, 3), self.row('20260908090000', 300, 2)]
        bars = report.minute_bars(rows, dt.datetime(2026, 9, 8, 14, tzinfo=report.KST))
        self.assertEqual([b['vwap'] for b in bars], [100, 175, 300])
        aggregated = report.three_minute(bars)
        self.assertEqual(aggregated[0]['volume'], 4)
        self.assertEqual(aggregated[0]['vwap'], 175)

    def test_partial_three_minute_bar_does_not_use_after_cutoff(self):
        rows = [self.row('20260908135700', 100, 1), self.row('20260908135800', 110, 1), self.row('20260908135900', 120, 1), self.row('20260908140000', 999, 1)]
        bars = report.minute_bars(rows, dt.datetime(2026, 9, 8, 14, tzinfo=report.KST))
        self.assertEqual(report.three_minute(bars)[-1]['high'], 120)

    def test_review_preserves_original_and_manual_bytes_and_is_idempotent(self):
        original = '내 최초 판단\n<!-- closing-bet:review:005930:start -->\n대기\n<!-- closing-bet:review:005930:end -->\n## 수동 매매일지\n<!-- closing-bet:manual -->\n매수 100원\n나만의 기록\n'
        updated = report.update_reviews(original, {'005930': '다음 날 결과'})
        self.assertTrue(updated.startswith('내 최초 판단\n'))
        self.assertEqual(updated.split('<!-- closing-bet:manual -->')[1], original.split('<!-- closing-bet:manual -->')[1])
        self.assertEqual(report.update_reviews(updated, {'005930': '다음 날 결과'}), updated)
        with self.assertRaises(ValueError):
            report.update_reviews(original, {'000660': '없는 후보'})

    def test_future_news_is_rejected(self):
        packet = {'cutoff': '2026-09-08T14:30:00+09:00'}
        a = {'sources': [{'url': 'https://example.com', 'published_at': '2026-09-08T14:31:00+09:00'}]}
        with self.assertRaisesRegex(ValueError, '미래 정보'):
            report.validate_analysis(packet, a)

    TARGET = {'CLOSING_BET_SLACK_USER_ID': 'UTEST000', 'CLOSING_BET_SLACK_WORKSPACE': 'example.slack.com'}

    def test_notification_claim_prevents_ambiguous_resend(self):
        with tempfile.TemporaryDirectory() as tmp, mock.patch.dict(os.environ, self.TARGET):
            path = Path(tmp) / 'published.json'
            report.save(path, {'notification': 'pending', 'filename': 'trading-26-09-08.md', 'path': '/approved/report.md'})
            self.assertTrue(report.notification(path, 'claim')['send'])
            self.assertFalse(report.notification(path, 'claim')['send'])
            report.notification(path, 'sent', 'https://slack.com/archives/example')
            self.assertEqual(report.notification(path, 'claim')['state'], 'sent')

    def test_notification_without_target_keeps_pending(self):
        with tempfile.TemporaryDirectory() as tmp, mock.patch.dict(os.environ, {'CLOSING_BET_SLACK_USER_ID': ''}), \
                mock.patch.object(report, 'ROOT', Path(tmp)):
            path = Path(tmp) / 'published.json'
            report.save(path, {'notification': 'pending', 'filename': 'trading-26-09-08.md', 'path': '/approved/report.md'})
            self.assertEqual(report.notification(path, 'claim')['state'], 'no_target')
            self.assertEqual(report.read(path)['notification'], 'pending')

if __name__ == '__main__':
    unittest.main()
