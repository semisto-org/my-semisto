# 2027-01-01: an e-mail asked for inside a transaction leaves once it commits.
#
# Solid Queue has its own database: its worker could pick the job up before the
# caller's transaction was committed, and the mailer then read the row as it was
# before. The first two gift vouchers sold never reached anyone this way
# (`expires_on` still nil, Sentry TERRANOVA-2026-2F and 2G). Rolled back, the
# transaction sends nothing.
ActiveSupport.on_load(:action_mailer) do
  ActionMailer::MailDeliveryJob.enqueue_after_transaction_commit = true
end
