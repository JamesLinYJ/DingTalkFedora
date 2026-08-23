# Contributing

Contributions for additional Fedora and RHEL-family releases are welcome.

Before opening a pull request:

1. Do not commit DingTalk DEB/RPM files or extracted proprietary payloads.
2. Run `make test`.
3. Run `make compat` when changing either compatibility spec or patch.
4. Keep installation paths scoped to DingTalk; do not replace distribution
   OpenLDAP, Pango, FFmpeg or Qt packages.
5. Describe the distribution release and architecture used for testing.
