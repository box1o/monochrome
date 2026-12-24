"""Validate the portable Home Assistant bundle without contacting a live instance."""

import json
import re
import subprocess
import tempfile
from pathlib import Path

import yaml

ROOT = Path(__file__).resolve().parents[1]


class Loader(yaml.SafeLoader):
    pass


def load(path):
    with path.open(encoding="utf-8") as stream:
        return yaml.load(stream, Loader=Loader)


def include(loader, node):
    return load(Path(loader.name).parent / loader.construct_scalar(node))


Loader.add_constructor("!include", include)
Loader.add_constructor("!secret", lambda loader, node: "!secret " + loader.construct_scalar(node))


def check_dashboard(path):
    dashboard = load(path)
    views = dashboard["views"]
    assert len({view["path"] for view in views}) == len(views) == 9
    assert all(view["theme"] == "Mono" for view in views)
    text = json.dumps(dashboard)
    assert "bypass_entity" not in text
    assert "sensor.vk_pc" not in text
    assert len(set(re.findall(r"sensor\.pve_\w+", text))) == 63
    for field in ("codes", "users", "url_path", "intent_uri"):
        for value in re.findall(rf'"{field}": ([^,}}]+)', text):
            assert value.startswith('"!secret '), field


def main():
    with tempfile.TemporaryDirectory() as tmp:
        out = Path(tmp) / "restore"
        subprocess.run(["bash", "home-assistant/build.sh", out], cwd=ROOT, check=True)
        theme = load(out / "themes/mono.yaml")["Mono"]
        assert "dark" in theme["modes"]
        for name in ("overview", "kiosk"):
            check_dashboard(out / f"dashboards/{name}.yaml")
        packages = list((out / "packages").glob("*.yaml"))
        assert len(packages) == 11
        for package in packages:
            assert re.fullmatch("[a-z_]+", package.stem)
            assert isinstance(load(package), dict)
        for module in (out / "www").glob("*.js"):
            subprocess.run(["node", "--check", "--input-type=module"], input=module.read_bytes(), check=True)
    print("Home Assistant bundle checks passed.")


if __name__ == "__main__":
    main()
