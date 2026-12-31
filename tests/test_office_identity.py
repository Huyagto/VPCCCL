from io import BytesIO
from pathlib import Path
import json
import sys
import unittest
from types import SimpleNamespace
from unittest.mock import Mock
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/'office'))
from vpcc_office.services.cenm_identity import CenmIdentity, clear_identity, remember_identity


class IdentityTests(unittest.TestCase):
    def test_pipe_payload_and_clear(self):
        identity=CenmIdentity('fixture-user','private-fixture-password')
        pipe=BytesIO();identity.write_to(pipe)
        self.assertEqual(json.loads(pipe.getvalue()),{'username':'fixture-user','password':'private-fixture-password'})
        self.assertNotIn('private-fixture-password',repr(identity))
        secret=identity._password
        identity.clear()
        self.assertEqual(secret,bytearray())
        with self.assertRaises(ValueError):identity.write_to(BytesIO())

    def test_only_matching_verified_session_is_reused_and_old_secret_is_cleared(self):
        office=SimpleNamespace(require=lambda:{'name':'fixture-user'})
        old=CenmIdentity('old','old-secret');office.cenm_identity=old
        with self.assertRaises(PermissionError):
            remember_identity(office,SimpleNamespace(authenticated=False,username='fixture-user'),'secret')
        self.assertEqual(old._password,bytearray())
        with self.assertRaises(PermissionError):
            remember_identity(office,SimpleNamespace(authenticated=True,username='someone-else'),'secret')
        remember_identity(office,SimpleNamespace(authenticated=True,username='fixture-user'),'new-secret')
        current=office.cenm_identity
        clear_identity(office)
        self.assertIsNone(office.cenm_identity)
        self.assertEqual(current._password,bytearray())
