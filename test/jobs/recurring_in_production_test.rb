require "test_helper"

# `config/recurring.yml` has one list per environment. On 2026-12-23 the Mail
# space went live with its tasks in the development list only: the mailboxes
# were read once, when connected, and never again.
class RecurringInProductionTest < ActiveSupport::TestCase
  # Has never run in production: turning it on reminds every author with an
  # overdue page at once, so it waits for a decision.
  WAITING = %w[PlaybookRevisionJob].freeze

  test "every task scheduled in development is scheduled in production" do
    lists = ActiveSupport::ConfigurationFile.parse(Rails.root.join("config/recurring.yml"))
    classes = lists.transform_values { |tasks| tasks.values.filter_map { |t| t["class"] } }

    assert_empty classes.fetch("development") - classes.fetch("production") - WAITING
  end
end
