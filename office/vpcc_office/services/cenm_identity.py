"""A verified CENM login retained only for this Office session, never persisted."""
import json


class CenmIdentity:
    def __init__(self, username, password):
        self.username = username
        self._password = bytearray(password.encode('utf-8'))

    def __repr__(self):
        return '<CenmIdentity: private session>'

    def write_to(self, stream):
        if not self._password:
            raise ValueError('Phiên đăng nhập CENM đã đóng. Hãy đăng nhập lại ở màn hình ngoài.')
        payload = bytearray((json.dumps({'username': self.username, 'password': self._password.decode('utf-8')}, ensure_ascii=True)+'\n').encode('ascii'))
        try:
            stream.write(payload)
            stream.flush()
        finally:
            for index in range(len(payload)): payload[index] = 0

    def clear(self):
        for index in range(len(self._password)): self._password[index] = 0
        self._password.clear()


def clear_identity(office):
    identity = getattr(office, 'cenm_identity', None)
    if identity: identity.clear()
    office.cenm_identity = None


def remember_identity(office, session, password):
    clear_identity(office)
    if not session.authenticated or session.username.casefold() != office.require()['name'].casefold():
        raise PermissionError('Cần đăng nhập CENM của đúng tài khoản ở màn hình ngoài.')
    office.cenm_identity = CenmIdentity(session.username, password)
