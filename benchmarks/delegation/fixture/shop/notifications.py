"""Outgoing notifications (the transport is stubbed out)."""


def send_email(to: str, subject: str) -> bool:
    if "@" not in to:
        print(f"ERROR: cannot send email to {to}")
        return False
    if not subject:
        print(f"WARNING: empty subject for email to {to}")
    print(f"email sent to {to}: {subject}")
    return True


def send_sms(number: str, text: str) -> bool:
    if not number.startswith("+"):
        print(f"ERROR: invalid phone number {number}")
        return False
    if len(text) > 160:
        print(f"WARNING: sms to {number} truncated")
        text = text[:160]
    print(f"sms sent to {number}")
    return True
