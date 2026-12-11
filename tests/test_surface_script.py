"""Regression tests for the native-declaration parser in sync-cortex-mcp-surface.py."""

from __future__ import annotations

import importlib.util
from pathlib import Path

import pytest


SCRIPT = Path(__file__).parent.parent / "scripts" / "sync-cortex-mcp-surface.py"


@pytest.fixture(scope="module")
def sync_module():
    spec = importlib.util.spec_from_file_location("sync_surface", SCRIPT)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


class _FakeTree:
    def __init__(self, files: dict[str, str], modules: dict[str, list[str]], handlers: dict[str, list[str]]):
        self.files = files
        self._modules = modules
        self._handlers = handlers

    def module_files(self, suffix: str) -> dict[str, list[str]]:
        if suffix == "Module.cpp":
            return self._modules
        if suffix == "CommandHandler.cpp":
            return self._handlers
        return {}

    def read(self, rel: str) -> str:
        return self.files[rel]


def _handler(command: str, *params: str) -> str:
    declarations = [f'FCortexCommandInfo{{ TEXT("{command}"), TEXT("Description") }}']
    declarations.extend(f'.Required(TEXT("{param}"), TEXT("string"), TEXT("Param"))' for param in params)
    return "TArray<FCortexCommandInfo> GetSupportedCommands() const\n{\n\treturn {\n\t\t" + "\n\t\t".join(declarations) + "\n\t};\n}\n"


def test_two_inline_registrations_keep_their_own_declarations(sync_module):
    module = "Module.cpp"
    files = {
        module: (
            'RegisterDomain(TEXT("core"), TEXT("Core"), TEXT("1.0.0"), MakeShared<FCoreCommandHandler>());\n'
            'RegisterDomain(TEXT("object"), TEXT("Object"), TEXT("1.0.0"), MakeShared<FObjectCommandHandler>());\n'
        ),
        "CoreCommandHandler.cpp": _handler("save_asset", "asset_path"),
        "ObjectCommandHandler.cpp": _handler("describe", "object_path"),
    }
    tree = _FakeTree(
        files,
        {"CortexFake": [module]},
        {"CortexFake": ["CoreCommandHandler.cpp", "ObjectCommandHandler.cpp"]},
    )

    domains = sync_module.declared_domains(tree)

    assert set(domains["core"]["commands"]) == {"save_asset"}
    assert domains["core"]["commands"]["save_asset"] == {"asset_path"}
    assert set(domains["object"]["commands"]) == {"describe"}
    assert domains["object"]["commands"]["describe"] == {"object_path"}


def test_variable_handler_registration_resolves_the_nearest_declaration(sync_module):
    module = "Module.cpp"
    files = {
        module: (
            "auto HandlerA = MakeShared<FACommandHandler>();\n"
            'RegisterDomain(TEXT("a"), TEXT("A"), TEXT("1.0.0"), HandlerA);\n'
            "auto HandlerB = MakeShared<FBCommandHandler>();\n"
            'RegisterDomain(TEXT("b"), TEXT("B"), TEXT("1.0.0"), HandlerB);\n'
        ),
        "ACommandHandler.cpp": _handler("a_command", "a_param"),
        "BCommandHandler.cpp": _handler("b_command", "b_param"),
    }
    tree = _FakeTree(
        files,
        {"CortexFake": [module]},
        {"CortexFake": ["ACommandHandler.cpp", "BCommandHandler.cpp"]},
    )

    domains = sync_module.declared_domains(tree)

    assert set(domains["a"]["commands"]) == {"a_command"}
    assert domains["a"]["commands"]["a_command"] == {"a_param"}
    assert set(domains["b"]["commands"]) == {"b_command"}
    assert domains["b"]["commands"]["b_command"] == {"b_param"}


def test_unprefixed_handler_file_matches_the_class_suffix(sync_module):
    module = "Module.cpp"
    files = {
        module: 'RegisterDomain(TEXT("solo"), TEXT("Solo"), TEXT("1.0.0"), MakeShared<FSoloCommandHandler>());\n',
        "CortexSoloCommandHandler.cpp": _handler("solo_command", "solo_param"),
    }
    tree = _FakeTree(files, {"CortexFake": [module]}, {"CortexFake": ["CortexSoloCommandHandler.cpp"]})

    domains = sync_module.declared_domains(tree)

    assert set(domains["solo"]["commands"]) == {"solo_command"}
    assert domains["solo"]["commands"]["solo_command"] == {"solo_param"}


def test_unresolved_multi_domain_registration_refuses(sync_module):
    module = "Module.cpp"
    files = {
        module: (
            'RegisterDomain(TEXT("one"), TEXT("One"), TEXT("1.0.0"), MakeShared<FOneCommandHandler>());\n'
            'RegisterDomain(TEXT("two"), TEXT("Two"), TEXT("1.0.0"), MakeShared<FTwoCommandHandler>());\n'
        ),
        "UnrelatedHandler.cpp": _handler("unrelated_command", "unrelated_param"),
    }
    tree = _FakeTree(files, {"CortexFake": [module]}, {"CortexFake": ["UnrelatedHandler.cpp"]})

    with pytest.raises(SystemExit):
        sync_module.declared_domains(tree)
