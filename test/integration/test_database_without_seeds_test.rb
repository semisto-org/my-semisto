require "test_helper"

# `db:prepare` plays `db/seeds.rb` on a database it has just created. On the
# test database that left seeded rows outside the fixtures (two campfire lines
# held by seeded user 1), and the first run of every fresh worktree died in
# PG::ForeignKeyViolation once the fixtures had replaced `users`. The test
# database therefore declares `seeds: false` (config/database.yml).
class TestDatabaseWithoutSeedsTest < ActiveSupport::TestCase
  test "db:prepare never seeds the test databases" do
    configs = ActiveRecord::Base.configurations.configs_for(env_name: "test")

    assert_not_empty configs
    configs.each do |config|
      assert_not config.seeds?, "#{config.name} would receive db/seeds.rb on db:prepare"
    end
  end
end
