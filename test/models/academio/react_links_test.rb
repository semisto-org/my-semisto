require "test_helper"

# Les liens de l'Academy en React : chaque adresse que l'API donne à l'écran est
# une page de l'app (`/app/…`), jamais une page v1 Hotwire. Ce test fige les adresses
# et balaie les sérialiseurs et contrôleurs de l'API Academy : une route v1
# (`academio_*_path`, `project_path`, `schedule_entry_path`…) n'y entre pas par
# mégarde.
class Academio::ReactLinksTest < ActiveSupport::TestCase
  L = Academio::ReactLinks

  test "le catalogue et les types d'activité" do
    assert_equal "/app/academy/types", L.types
    assert_equal "/app/academy/types/new", L.new_type
    assert_equal "/app/academy/types/4", L.type(4)
    assert_equal "/app/academy/types/4/workflow", L.type_workflow(4)
    assert_equal "/app/academy/types/4/costs", L.type_costs(4)
    assert_equal "/app/academy/types/4/sessions", L.type_sessions(4)
    assert_equal "/app/academy/types/{id}/sessions", L.type_sessions("{id}")
    assert_equal "/app/academy/sessions/new?type=4", L.organize(4)
    assert_equal "/app/academy/sessions/new", L.organize
  end

  test "une session, son workflow et ses séances" do
    assert_equal "/app/academy/sessions/9", L.session(9)
    assert_equal "/app/academy/sessions/9/tasks", L.session(9, "tasks")
    assert_equal "/app/academy/sessions/9/workflow", L.session_workflow(9)
    assert_equal "/app/academy/sessions/9/classes/new", L.new_class_session(9)
    assert_equal "/app/academy/sessions/9/classes/12", L.class_session(9, 12)
  end

  test "les codes promo, les idées et les contacts" do
    assert_equal "/app/academy/settings/promo-codes", L.promo_codes
    assert_equal "/app/academy/settings/promo-codes/new", L.new_promo_code
    assert_equal "/app/academy/settings/promo-codes/3", L.promo_code(3)
    assert_equal "/app/academy/ideas", L.ideas
    assert_equal "/app/academy/ideas/new", L.new_idea
    assert_equal "/app/academy/ideas/3", L.idea(3)
    assert_equal "/app/academy/contacts/5/edit", L.contact_to_edit(5)
  end

  test "une séance est un événement de l'agenda : sa page, son composer, et un composer neuf pour le projet de la session" do
    assert_equal "/app/events/70", L.event(70)
    assert_equal "/app/events/70/edit", L.event_to_edit(70)
    assert_equal "/app/events/new?target_project_id=11", L.new_event(project_id: 11)
    assert_equal "/app/events/new?date=2027-03-15&target_project_id=11", L.new_event(project_id: 11, date: "2027-03-15")
  end

  test "un projet, et une dépense à enregistrer" do
    assert_equal "/app/projects/11", L.project(11)
    assert_equal "/app/projects/11/tasks", L.project(11, "tasks")
    assert_equal "/app/administration/expenses?record=new", L.new_expense
    assert_equal "/app/administration/expenses", L.expenses
  end

  test "l'activité d'une session mène à sa session React, sinon à son projet React" do
    with = Struct.new(:training_root, :id)
    assert_equal "/app/academy/sessions/9/overview", L.session_or_project(with.new(Struct.new(:id).new(9), 11))
    assert_equal "/app/projects/11", L.session_or_project(with.new(nil, 11))
  end

  # Ce que l'API Academy construit encore avec une route Rails : des fichiers (CSV, blobs)
  # et des pages publiques (inscription, paiement), jamais une page v1.
  ALLOWED = %w[rails_blob_path public_registration_path public_payment_path participant_list_answers_path].freeze
  V1 = /\b(?:academio_\w+|[a-z_]*project|participant_list(?:_\w+)?|schedule_entry|edit_schedule_entry|new_schedule_schedule_entry|administratio_\w+|contacto_\w+)_(?:path|url)\b/

  test "aucun sérialiseur ni contrôleur de l'API Academy ne construit un lien vers une page v1" do
    files = Dir[Rails.root.join("app/serializers/academy_*.rb")] + Dir[Rails.root.join("app/controllers/api/v1/my_academy_*.rb")]
    assert_operator files.size, :>, 40
    mistakes = files.flat_map do |f|
      File.readlines(f).each_with_index.filter_map do |row, i|
        code = row.chomp.sub(/#(?!\{).*\z/, "")
        found = code.scan(V1).reject { |m| ALLOWED.include?(m) }
        "#{Pathname.new(f).relative_path_from(Rails.root)}:#{i + 1} #{found.join(", ")}" if found.any?
      end
    end
    assert_empty mistakes, "des liens vers une page v1 : passe par Academio::ReactLinks"
  end

  test "aucune chaîne de ces fichiers ne pointe vers une page v1 en dur" do
    files = Dir[Rails.root.join("app/serializers/academy_*.rb")] + Dir[Rails.root.join("app/controllers/api/v1/my_academy_*.rb")] +
               [ Rails.root.join("app/models/academio/react_links.rb").to_s ]
    mistakes = files.flat_map do |f|
      File.readlines(f).each_with_index.filter_map do |row, i|
        "#{Pathname.new(f).relative_path_from(Rails.root)}:#{i + 1}" if row.chomp.sub(/#(?!\{).*\z/, "").match?(%r{"/(?:academio|participant_lists|schedule_entries|projects|administratio)/})
      end
    end
    assert_empty mistakes
  end
end
