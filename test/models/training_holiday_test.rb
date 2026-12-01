require "test_helper"

# Phase 6b.2 — TrainingHoliday : référentiel hub-scopé (ISC-204), patron Tag/Pole.
class TrainingHolidayTest < ActiveSupport::TestCase
  setup { @hub = hubs(:wallonie) }

  test "hub-scopé : refuse la création sans hub" do
    assert_predicate TrainingHoliday, :hub_scoped?
    holiday = TrainingHoliday.new(date: Date.new(2026, 4, 6))
    assert_not holiday.valid?
    assert_includes holiday.errors.attribute_names, :hub
  end

  test "exige une date" do
    assert_not @hub.training_holidays.new(date: nil).valid?
  end

  test "date unique par hub" do
    @hub.training_holidays.create!(date: Date.new(2026, 4, 6))
    dup = @hub.training_holidays.new(date: Date.new(2026, 4, 6))
    assert_not dup.valid?
    assert_includes dup.errors.attribute_names, :date
  end

  test "isolation : la même date est libre dans un autre hub" do
    @hub.training_holidays.create!(date: Date.new(2026, 4, 6))
    assert hubs(:catalunya).training_holidays.new(date: Date.new(2026, 4, 6)).valid?
  end

  test "le libellé est facultatif" do
    assert @hub.training_holidays.new(date: Date.new(2026, 4, 6)).valid?
  end

  test "upcoming : les congés à venir, prochains d'abord" do
    past   = @hub.training_holidays.create!(date: Date.current - 3)
    soon   = @hub.training_holidays.create!(date: Date.current + 2)
    later  = @hub.training_holidays.create!(date: Date.current + 10)
    result = @hub.training_holidays.upcoming.to_a
    assert_equal [ soon, later ], result
    assert_not_includes result, past
  end
end
