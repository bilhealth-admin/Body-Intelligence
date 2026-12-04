import json
import unittest
from unittest.mock import Mock, patch

from bil_cloud_restore_cycle_runner import loopback_base
from bil_cloud_restore_v2_server import Fixture, ROOT


class CycleLoopbackTest(unittest.TestCase):
    def test_owned_fixture_endpoint_is_preserved(self):
        self.assertEqual(loopback_base('http://127.0.0.1:55435'), 'http://127.0.0.1:55435')
        self.assertEqual(loopback_base('http://127.0.0.1:55435/'), 'http://127.0.0.1:55435')

    def test_corruption_cannot_send_cleanup_to_a_remote_service(self):
        for value in ['https://example.com:54321', 'http://example.com:54321',
                      'http://127.0.0.1.example.com:54321', 'http://127.0.0.1:54321@evil.invalid',
                      'http://user@127.0.0.1:54321', 'http://127.0.0.1:54321\n']:
            with self.assertRaises(ValueError):
                loopback_base(value)

    def test_ambiguous_paths_ports_and_non_urls_fail_closed(self):
        for value in [None, {}, '', 'http://127.0.0.1', 'http://127.0.0.1:0',
                      'http://127.0.0.1:99999', 'http://127.0.0.1:54321/rest/v1',
                      'http://127.0.0.1:54321?target=other', 'http://127.0.0.1:54321#other']:
            with self.assertRaises(ValueError):
                loopback_base(value)

    def test_sidecar_mode_demands_explicit_fixture_before_any_sql(self):
        with patch.object(Fixture, 'execute') as execute:
            with self.assertRaisesRegex(ValueError, 'dedicated proposed-schema'):
                Fixture('unused-psql', sidecars=True)
            execute.assert_not_called()

    def test_even_generated_database_name_cannot_cleanup_other_cluster(self):
        cases = (
            (False, "select current_setting('data_directory');", str(ROOT)),
            (
                True,
                "select json_build_array(current_user, host(inet_server_addr()), "
                "current_setting('data_directory'));",
                json.dumps(['bil_test_superuser', '127.0.0.1', str(ROOT)]),
            ),
        )
        for diary_events, identity_sql, other_cluster in cases:
            with self.subTest(diary_events=diary_events):
                fixture = object.__new__(Fixture)
                fixture.database = 'bil_qa_restore_20261203010203'
                fixture.fixture_data_dir = ROOT / 'build/cloud-restore-v2/expected/pgdata'
                fixture.diary_events = diary_events
                fixture.execute = Mock(return_value=[other_cluster])
                with self.assertRaisesRegex(ValueError, 'not the dedicated fixture cluster'):
                    fixture.close()
                # The sole SQL statement inspects ownership, so cleanup issued no DROP.
                fixture.execute.assert_called_once_with(identity_sql, database='postgres')


if __name__ == '__main__':
    unittest.main()
