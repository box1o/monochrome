#!/usr/bin/env python3
"""Cheap TLS reachability check; does not start video capture."""

import socket
import ssl
import sys

try:
    context = ssl.create_default_context(cafile=sys.argv[2])
    with socket.create_connection((sys.argv[1], 8554), timeout=5) as connection:
        with context.wrap_socket(connection, server_hostname="localhost"):
            print("ON")
except (OSError, ssl.SSLError):
    print("OFF")
