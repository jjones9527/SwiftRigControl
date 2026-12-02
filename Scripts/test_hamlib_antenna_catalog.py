#!/usr/bin/env python3
import importlib.util
from pathlib import Path
import unittest
import sys
sys.dont_write_bytecode = True

spec = importlib.util.spec_from_file_location('antenna_catalog', Path(__file__).with_name('hamlib-antenna-catalog.py'))
catalog = importlib.util.module_from_spec(spec)
spec.loader.exec_module(catalog)


class AntennaDeclarationTests(unittest.TestCase):
    def test_both_literal_and_actual_tab_are_supported(self):
        for space in ('\t', '\\t'):
            text = f'Can get Ant:{space}Y\nCan set Ant:{space}N\n'
            self.assertEqual(catalog.antenna_hooks(text), dict(get=True, set=False))

    def test_missing_declaration_is_not_no_support(self):
        with self.assertRaises(ValueError):
            catalog.antenna_hooks('Can get Ant:\tY\n')


if __name__ == '__main__':
    unittest.main()
