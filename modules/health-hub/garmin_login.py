"""One interactive Garmin Connect login (password + MFA code) that saves tokens.

Usage: garmin_login.py <token dir> [<token dir> ...]

Each directory gets its own login, so the unattended jobs (garmin-fetch, the
TrainerDay bridge) never refresh each other's tokens. Nothing is stored but the
tokens: the password is asked here and forgotten. Run through
`sudo health-hub-login`, which runs this as the health-hub user.
"""

import getpass
import sys

from garminconnect import Garmin


def main() -> int:
    dirs = sys.argv[1:]
    if not dirs:
        print(__doc__, file=sys.stderr)
        return 2
    email = input("Garmin Connect email: ").strip()
    password = getpass.getpass("Garmin Connect password: ")
    for d in dirs:
        print(f"\nLogging in for {d} (Garmin sends a new MFA code each time)")
        garmin = Garmin(
            email=email,
            password=password,
            prompt_mfa=lambda: input("MFA code: ").strip(),
        )
        garmin.login(tokenstore=d)
        print(f"OK: tokens saved in {d} for {garmin.get_full_name()}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
