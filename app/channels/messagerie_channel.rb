# frozen_string_literal: true

# Former name of `MessagingChannel`. A tab opened before 2026-12-31 still
# subscribes under it: without this alias it would lose live updates until it
# is reloaded.
MessagerieChannel = MessagingChannel
