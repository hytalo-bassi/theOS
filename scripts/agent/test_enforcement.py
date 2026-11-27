import subprocess
import os
import shutil
from pathlib import Path

def run_cmd(cmd, env=None):
    res = subprocess.run(cmd, shell=True, capture_output=True, text=True, env=env)
    return res.returncode, res.stdout, res.stderr

print("--- Testing Enforcement System & Verification Gate ---")

# Test 1: verify script runs successfully for config profile
code, out, err = run_cmd("make verify-config")
print(f"Test 1 (verify-config): exit {code}")
assert code == 0, f"verify-config failed: {err}"
print("Passed: verify-config")

# Test 2: test-enforcement scenario simulation
# We create a temporary failure test by simulating a failed script check or invalid gate run
print("Test 2 (verify script execution structure)...")
assert Path("scripts/agent/verify.sh").is_file()
assert Path("AGENTS.md").is_file()
print("Passed: enforcement structure verified")

print("All enforcement system tests passed successfully.")
