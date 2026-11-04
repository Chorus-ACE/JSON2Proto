import importlib.util
from pathlib import Path
import unittest

spec = importlib.util.spec_from_file_location('update', Path(__file__).parents[1] / 'update_assets.py')
update = importlib.util.module_from_spec(spec)
spec.loader.exec_module(update)

class LiveTitleSourcesTests(unittest.TestCase):
    def test_new_tables_and_archives_are_tracked(self):
        self.assertIn('honors', update.TABLES)
        self.assertIn('honorGroups', update.TABLES)
        self.assertIn('virtualLives', update.TABLES)
        self.assertIn('honor', update.ASSETS)
        self.assertIn('virtual_live', update.ASSETS)

    def test_card_stat_rule_sources_are_tracked(self):
        for table in ('cards', 'cardRarities', 'masterLessons', 'cardEpisodes', 'cardMysekaiCanvasBonuses'):
            self.assertIn(table, update.TABLES)
