# Security policy

OSB reads the camera and types into other apps, so security bugs here can be serious.

## What counts

- Anything that makes OSB **type, paste or press keys** without the user confirming. This includes auto-send firing early, delivery reaching the wrong app, and stop keys sent to an app that isn't the target.
- Anything that lets text from another app or file **control what OSB sends** (prompt injection into the delivery path).
- The **clipboard** not being restored, or its contents leaking.
- Camera frames or landmark data being **written or sent** anywhere unexpected.
- The **emergency stop failing** to clear pending state.

## Reporting

Please **don't open a public issue.** Use GitHub's private vulnerability reporting: the repository's **Security** tab › **Report a vulnerability**. Include steps to reproduce and, if you can, a captured debug session (menu › Capture debug session; it contains landmarks only, no video).

We aim to acknowledge reports within 7 days and to fix or mitigate confirmed issues before disclosing them.

## Supported versions

Only the latest release, and `main`, receive security fixes during 0.x.
