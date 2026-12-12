"""Exercise the same empty TCP wake exchange as the desktop Client on loopback."""
import socket
import subprocess
import sys
import time


def main(executable):
    replies = (
        (b"OK wake ", b"request accepted\r\n"),
        (b"ERROR wake MAC is not configured for this forwarding row\n",),
        (b"OK\n",),
        (b"OK \xff\n",),
        (b"OK " + b"a" * 509,),  # full response budget without a newline
        (),  # silent relay
    )
    with socket.create_server(("127.0.0.1", 0)) as listener:
        listener.settimeout(8)
        port = str(listener.getsockname()[1])
        with subprocess.Popen([executable, port]) as process:
            try:
                for parts in replies:
                    connection, _ = listener.accept()
                    with connection:
                        connection.settimeout(4)
                        for part in parts:
                            connection.sendall(part)
                            time.sleep(0.01)
                        if connection.recv(1):
                            raise RuntimeError("Wake PC must not transmit a payload")
                if process.wait(timeout=4):
                    raise RuntimeError("Native bookmark checks failed")
            finally:
                if process.poll() is None:
                    process.kill()


if __name__ == "__main__":
    main(sys.argv[1])
