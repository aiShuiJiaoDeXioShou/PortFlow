"""End-to-end local forwarding test. Uses temporary keys and loopback only."""
import getpass, json, os, pathlib, socket, subprocess, sys, tempfile, threading, time
from contextlib import closing
from socketserver import TCPServer, StreamRequestHandler
from pathlib import Path

cli = Path(sys.argv[1] if len(sys.argv)>1 else '.build/release/portflow').resolve()
class Echo(StreamRequestHandler):
    def handle(self):
        self.wfile.write(self.rfile.readline())

def port():
    with closing(socket.socket()) as s:
        s.bind(('127.0.0.1',0))
        return s.getsockname()[1]

with tempfile.TemporaryDirectory(prefix='pf-',dir='/tmp') as tmp, TCPServer(('127.0.0.1',0),Echo) as echo:
    threading.Thread(target=echo.serve_forever,daemon=True).start()
    d=Path(tmp)
    for name in ('server','client'):
        subprocess.run(['/usr/bin/ssh-keygen','-q','-t','ed25519','-N','','-f',d/name],check=True)
    ssh_port,local=port(),port()
    config=d/'sshd_config'
    config.write_text(f'''ListenAddress 127.0.0.1
Port {ssh_port}
HostKey {d}/server
AuthorizedKeysFile {d}/client.pub
PidFile {d}/server.pid
AllowUsers {getpass.getuser()}
PasswordAuthentication no
KbdInteractiveAuthentication no
AuthenticationMethods publickey
AllowTcpForwarding local
PermitOpen 127.0.0.1:{echo.server_address[1]}
MaxSessions 0
UsePAM no
StrictModes no
''')
    env=dict(os.environ,PORTFLOW_HOME=str(d/'Test Store'))
    def run(*args,body=None,code=0):
        r=subprocess.run([cli,*args],env=env,input=json.dumps(body),text=True,capture_output=True,timeout=25)
        assert r.returncode==code, (args,r.returncode,r.stderr,r.stdout)
        return json.loads(r.stderr if code else r.stdout)
    def server():
        p=subprocess.Popen(['/usr/sbin/sshd','-D','-e','-f',config],stderr=open(d/'server.log','a'))
        time.sleep(.3)
        assert p.poll() is None,(d/'server.log').read_text()
        return p
    def check():
        with socket.create_connection(('127.0.0.1',local),timeout=3) as conn:
            conn.sendall(b'portflow-echo\n')
            assert conn.recv(1024)==b'portflow-echo\n'
    def wait(state):
        for _ in range(80):
            result=run('status','demo')
            if result['state']==state:return
            time.sleep(.2)
        raise AssertionError(result)
    spec=dict(id='demo',name='Test',user=getpass.getuser(),sshHost='127.0.0.1',sshPort=ssh_port,
              identityFile=str(d/'client'),localPort=local,remotePort=echo.server_address[1])
    run('apply',body=spec)
    proc=server()
    try:
        with closing(socket.socket()) as sock:
            sock.bind(('127.0.0.1',local))
            sock.listen(1)
            assert '已被占用' in run('start','demo',code=5)['message']
        print('occupied port rejected',flush=True)
        print(run('start','demo'),flush=True)
        wait('connected')
        check()
        original=run('start','demo')
        assert original['state']=='connected'
        run('apply',body={**spec,'name':'测试改名','connectOnLaunch':True})
        time.sleep(1.3)
        assert original == run('status','demo')
        check()
        assert run('restart','demo')['state']=='connected'
        check()
        print('SSH forwarding, idempotent start and restart OK',flush=True)
        # Stop the ephemeral server, including its active session.
        def children(pid):
            ids=subprocess.run(['pgrep','-P',str(pid)],capture_output=True,text=True).stdout.split()
            return [int(x) for x in ids]
        sessions=children(proc.pid)
        proc.terminate();proc.wait(timeout=4)
        assert sessions
        for child in sessions:
            try: os.kill(child,15)
            except ProcessLookupError: pass
        wait('retrying')
        proc=server()
        wait('connected')
        check()
        print('recovery OK',flush=True)
        local=port()
        run('apply',body={**spec,'localPort':local})
        time.sleep(1.3)
        wait('connected')
        check()
        assert run('stop','demo')['state']=='stopped'
        assert len(run('logs','demo'))>4
        run('delete','demo')
        assert run('status')==[]
        print('live reconfigure, stop, log, delete OK')
    except Exception:
        print((d/'server.log').read_text()[-1300:])
        print(run('logs','demo'))
        raise
    finally:
        if run('list'): run('stop','demo')
        proc.terminate();proc.wait(timeout=4)
        echo.shutdown()
