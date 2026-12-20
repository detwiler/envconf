# Makefile.am

if HAVE_WSL
dist_profile_DATA = wsl-ssh-agent.sh

check-local:
	$(AM_V_at)$(SHELL) "$(srcdir)/test-wsl-ssh-agent.sh" \
	  "$(srcdir)/wsl-ssh-agent.sh"
endif

EXTRA_DIST = test-wsl-ssh-agent.sh
