require "test_helper"

# Semisto Experience (2026-10-07) — un créneau ouvert aux formateurs : la date
# limite par défaut (trois mois avant), les heures, l'état lu par l'écran, et
# l'isolation du hub (type Experience et lieu du hub seulement).
class ExperienceSlotTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
    @type = @hub.training_types.create!(name: "Semisto Experience", experience: true)
    @venue = @hub.training_locations.create!(name: "Naninne")
  end

  def slot(**attrs)
    @hub.experience_slots.new({ training_type: @type, training_location: @venue, date: Date.new(2027, 3, 13),
                                start_time: "09:30", end_time: "15:30" }.merge(attrs))
  end

  test "sans date limite, les propositions ferment trois mois avant" do
    s = slot
    assert s.save, s.errors.full_messages.to_sentence
    assert_equal Date.new(2026, 12, 13), s.proposals_deadline
    assert_equal 360, s.duration_minutes
  end

  test "la fin doit suivre le début, la date limite précéder la date" do
    s = slot(end_time: "09:00")
    assert_not s.valid?
    assert s.errors.of_kind?(:end_time, :after_start)

    s = slot(proposals_deadline: Date.new(2027, 4, 1))
    assert_not s.valid?
    assert s.errors.of_kind?(:proposals_deadline, :after_date)

    assert_not slot(start_time: "9h").valid?
  end

  test "le type doit être un type Experience du hub, le lieu un lieu du hub" do
    ordinary = @hub.training_types.create!(name: "Stage")
    assert_not slot(training_type: ordinary).valid?

    elsewhere = TrainingLocation.create!(hub: hubs(:catalunya), name: "Barcelona")
    s = slot(training_location: elsewhere)
    assert_not s.valid?
    assert s.errors.of_kind?(:training_location, :foreign)
  end

  test "l'état : ouverte, propositions closes, passée, fermée" do
    s = slot(proposals_deadline: Date.new(2027, 1, 31))
    assert_equal :open, s.state(Date.new(2027, 1, 31))
    assert s.accepting_proposals?(Date.new(2027, 1, 31))
    assert_equal :deadline_passed, s.state(Date.new(2027, 2, 1))
    assert_not s.accepting_proposals?(Date.new(2027, 2, 1))
    assert_equal :past, s.state(Date.new(2027, 3, 14))
    s.status = "closed"
    assert_equal :closed, s.state(Date.new(2027, 1, 1))
  end

  test "un type qui porte des dates ne se supprime pas ; un lieu se détache" do
    s = slot
    s.save!
    assert_not @type.destroy
    assert TrainingType.exists?(@type.id)
    @venue.destroy!
    assert_nil s.reload.training_location_id
  end

  test "le deuxième samedi du mois" do
    assert_equal Date.new(2027, 2, 13), ExperienceSlot.second_saturday(2027, 2)
    assert_equal Date.new(2027, 5, 8), ExperienceSlot.second_saturday(2027, 5) # le 1er mai est un samedi
    assert_equal Date.new(2026, 11, 14), ExperienceSlot.second_saturday(2026, 11)
  end

  test "ouvrir les deuxièmes samedis : seulement ceux qui laissent trois mois, sans doublon" do
    slot(date: Date.new(2027, 3, 13)).save!
    template = slot
    created = ExperienceSlot.open_second_saturdays!(hub: @hub, year: 2027, template: template, today: Date.new(2026, 10, 12))
    # Janvier (9) : date limite au 9 octobre, passée. Mars existe déjà.
    assert_equal [ 2, 4, 5, 6, 7, 8, 9, 10, 11, 12 ], created.map { |s| s.date.month }
    assert created.all? { |s| s.date.saturday? && s.training_location == @venue && s.start_time == "09:30" }
    assert_empty ExperienceSlot.open_second_saturdays!(hub: @hub, year: 2027, template: template, today: Date.new(2026, 10, 12))
  end

  test "le lieu d'office : les Jardins d'ici du hub" do
    assert_nil ExperienceSlot.default_location(@hub)
    gardens = @hub.training_locations.create!(name: "Jardins d’ici")
    assert_equal gardens, ExperienceSlot.default_location(@hub)
    assert_nil ExperienceSlot.default_location(hubs(:catalunya))
  end
end
