"""Tiny web app for the AKS training: shows which pod answered, plus health endpoint."""
import os
import socket

from flask import Flask, jsonify

app = Flask(__name__)
VERSION = os.getenv("APP_VERSION", "dev")


@app.get("/")
def index():
    return (
        f"<h1>Hello from AKS new version</h1>"
        f"<p>pod: {socket.gethostname()}</p>"
        f"<p>node: {os.getenv('NODE_NAME', 'unknown')}</p>"
        f"<p>version: {VERSION}</p>"
    )


@app.get("/healthz")
def healthz():
    return jsonify(status="ok", version=VERSION)
