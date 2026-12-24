#!/usr/bin/python3
"""Publish a read-only Proxmox snapshot to the local MQTT broker."""
import json
import os
import ssl
import subprocess
import time
from pathlib import Path
from urllib.request import Request, urlopen

config = Path(os.environ['CREDENTIALS_DIRECTORY'])
tls = ssl.create_default_context(cafile=config / 'ca.pem')
headers = {'Authorization': 'PVEAPIToken=' + (config / 'token').read_text().strip()}
host = os.environ["PVE_HOST"]
node_name = os.environ["PVE_NODE"]
topic = 'mono/proxmox/state'


def fetch(path):
    request = Request(f'https://{host}:8006/api2/json/' + path, headers=headers)
    with urlopen(request, context=tls, timeout=7) as response:
        return json.load(response)['data']


def publish(channel, data, retain=False):
    cmd = ['mosquitto_pub', '-q', '1', '-t', channel, '-s']
    if retain:
        cmd.append('-r')
    subprocess.run(cmd, input=json.dumps(data).encode(), check=True, timeout=8)


def snapshot():
    node = fetch(f"nodes/{node_name}/status")
    resources = fetch('cluster/resources')
    metrics = {}

    def add(key, value, unit=None):
        metrics[key] = (value, unit)

    def size(key, value):
        add(key, round(value / 2**30, 2), 'GiB')

    def percent(key, value):
        add(key, round(value * 100, 1), '%')

    add('status', 'online')
    percent('cpu', node['cpu'])
    percent('io_wait', node['wait'])
    add('load', float(node['loadavg'][0]))
    add('uptime', round(node['uptime'] / 3600, 1), 'h')
    size('swap', node['swap']['used'])
    mem = node['memory']
    size('memory', mem['used'])
    size('available', mem['available'])
    percent('ram', mem['used'] / mem['total'])
    guests = []
    for row in resources:
        if row.get("node") != node_name:
            continue
        if row['type'] == 'storage' and row['storage'] in ('local', 'local-lvm'):
            key = row['storage'].replace('-', '_')
            if row.get('maxdisk'):
                size(key + '_free', row['maxdisk'] - row['disk'])
                percent(key + '_used', row['disk'] / row['maxdisk'])
        if row['type'] not in ('qemu', 'lxc') or row.get('template'):
            continue
        guests.append(row)
        key = 'guest_' + str(row['vmid'])
        add(key, row['status'])
        percent(key + '_cpu', row.get('cpu', 0))
        size(key + '_memory', row.get('mem', 0))
        add(key + '_uptime', round(row.get('uptime', 0) / 3600, 1), 'h')
        for name in ('netin', 'netout', 'diskread', 'diskwrite'):
            if name in row:
                size(key + '_' + name, row[name])
    add('running', sum(r['status'] == 'running' for r in guests))
    add('guests', len(guests))
    return metrics


def discover(key, unit):
    uid = 'mono_pve_' + key
    definition = {
        'name': 'pve ' + key.replace('_', ' '),
        'unique_id': uid,
        'default_entity_id': 'sensor.pve_' + key,
        'state_topic': topic,
        'value_template': "{{ value_json.get('" + key + "', 'None') }}",
        'expire_after': 120,
        'device': {'identifiers': ['mono_proxmox_node'], 'name': 'proxmox',
                   'manufacturer': 'Proxmox', 'model': 'virtual environment'},
    }
    if unit:
        definition.update(unit_of_measurement=unit, state_class='measurement')
    publish('homeassistant/sensor/' + uid + '/config', definition, True)


if __name__ == '__main__':
    known = set()
    while True:
        metrics = snapshot()
        for key in sorted(metrics.keys() - known):
            discover(key, metrics[key][1])
            known.add(key)
        publish(topic, {key: value for key, (value, _) in metrics.items()})
        time.sleep(30)
