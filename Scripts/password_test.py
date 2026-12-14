"""Optional local Keychain + OpenSSH askpass integration test (requires asyncssh)."""
import asyncio, asyncssh, json, os, secrets, socket, sys, tempfile
from pathlib import Path

password=secrets.token_urlsafe()
class LocalServer(asyncssh.SSHServer):
    def password_auth_supported(self):
        return True
    def validate_password(self,user,candidate):
        return user=='portflowtest' and secrets.compare_digest(password,candidate)

async def test():
    with tempfile.TemporaryDirectory() as home:
        env=dict(os.environ, PORTFLOW_HOME=home)
        async def cli(*args,stdin=b''):
            proc=await asyncio.create_subprocess_exec(sys.argv[1],*args,env=env,
                stdin=asyncio.subprocess.PIPE,stdout=asyncio.subprocess.PIPE,stderr=asyncio.subprocess.PIPE)
            out,err=await asyncio.wait_for(proc.communicate(stdin),timeout=25)
            assert password.encode() not in out+err
            assert not proc.returncode,err.decode()
            return json.loads(out)
        async with await asyncssh.create_server(LocalServer,'127.0.0.1',0,
                server_host_keys=[asyncssh.generate_private_key('ssh-ed25519')]) as srv:
            with socket.socket() as sock:
                sock.bind(('127.0.0.1',0))
                port=sock.getsockname()[1]
            tunnel=dict(id='temp',name='Test',passwordAuth=True,sshHost='127.0.0.1',
                        sshPort=srv.get_port(),user='portflowtest',localPort=port,remotePort=12345)
            await cli('apply',stdin=json.dumps(tunnel).encode())
            try:
                await cli('password-set','temp',stdin=password.encode())
                result=await cli('start','temp')
                assert result['state']=='connected', result
                assert password not in (Path(home)/'tunnels.json').read_text()
                await cli('logs','temp')
                print('Temporary Keychain password authentication OK')
            finally:
                await cli('delete','temp')
asyncio.run(test())
