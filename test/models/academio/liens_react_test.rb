require "test_helper"

# Les liens de l'Academy en React : chaque adresse que l'API donne à l'écran est
# une page de l'app (`/app/…`), jamais une page v1 Hotwire. Ce test fige les adresses
# et balaie les sérialiseurs et contrôleurs de l'API Academy : une route v1
# (`academio_*_path`, `project_path`, `schedule_entry_path`…) n'y entre pas par
# mégarde.
class Academio::LiensReactTest < ActiveSupport::TestCase
  L = Academio::LiensReact

  test "le catalogue et les types d'activité" do
    assert_equal "/app/academy/types", L.types
    assert_equal "/app/academy/types/new", L.type_nouveau
    assert_equal "/app/academy/types/4", L.type(4)
    assert_equal "/app/academy/types/4/workflow", L.type_workflow(4)
    assert_equal "/app/academy/types/4/costs", L.type_couts(4)
    assert_equal "/app/academy/types/4/sessions", L.type_sessions(4)
    assert_equal "/app/academy/types/{id}/sessions", L.type_sessions("{id}")
    assert_equal "/app/academy/sessions/new?type=4", L.organiser(4)
    assert_equal "/app/academy/sessions/new", L.organiser
  end

  test "une session, son workflow et ses séances" do
    assert_equal "/app/academy/sessions/9", L.session(9)
    assert_equal "/app/academy/sessions/9/tasks", L.session(9, "tasks")
    assert_equal "/app/academy/sessions/9/workflow", L.workflow_de_session(9)
    assert_equal "/app/academy/sessions/9/classes/new", L.seance_neuve(9)
    assert_equal "/app/academy/sessions/9/classes/12", L.seance(9, 12)
  end

  test "les codes promo, les idées et les contacts" do
    assert_equal "/app/academy/settings/promo-codes", L.codes_promo
    assert_equal "/app/academy/settings/promo-codes/new", L.code_promo_neuf
    assert_equal "/app/academy/settings/promo-codes/3", L.code_promo(3)
    assert_equal "/app/academy/ideas", L.idees
    assert_equal "/app/academy/ideas/new", L.idee_neuve
    assert_equal "/app/academy/ideas/3", L.idee(3)
    assert_equal "/app/academy/contacts/5/edit", L.contact_a_modifier(5)
  end

  test "une séance est un événement de l'agenda : sa page, son composer, et un composer neuf pour le projet de la session" do
    assert_equal "/app/events/70", L.evenement(70)
    assert_equal "/app/events/70/edit", L.evenement_a_modifier(70)
    assert_equal "/app/events/new?target_project_id=11", L.evenement_neuf(projet_id: 11)
    assert_equal "/app/events/new?date=2027-03-15&target_project_id=11", L.evenement_neuf(projet_id: 11, date: "2027-03-15")
  end

  test "un projet, et une dépense à enregistrer" do
    assert_equal "/app/projects/11", L.projet(11)
    assert_equal "/app/projects/11/tasks", L.projet(11, "tasks")
    assert_equal "/app/administration/expenses?piece=nouvelle", L.depense_neuve
    assert_equal "/app/administration/expenses", L.depenses
  end

  test "l'activité d'une session mène à sa session React, sinon à son projet React" do
    avec = Struct.new(:training_root, :id)
    assert_equal "/app/academy/sessions/9/overview", L.session_ou_projet(avec.new(Struct.new(:id).new(9), 11))
    assert_equal "/app/projects/11", L.session_ou_projet(avec.new(nil, 11))
  end

  # Ce que l'API Academy construit encore avec une route Rails : des fichiers (CSV, blobs)
  # et des pages publiques (inscription, paiement), jamais une page v1.
  AUTORISEES = %w[rails_blob_path public_inscription_path public_payment_path participant_list_answers_path].freeze
  V1 = /\b(?:academio_\w+|[a-z_]*project|participant_list(?:_\w+)?|schedule_entry|edit_schedule_entry|new_schedule_schedule_entry|administratio_\w+|contacto_\w+)_(?:path|url)\b/

  test "aucun sérialiseur ni contrôleur de l'API Academy ne construit un lien vers une page v1" do
    fichiers = Dir[Rails.root.join("app/serializers/academy_*.rb")] + Dir[Rails.root.join("app/controllers/api/v1/my_academy_*.rb")]
    assert_operator fichiers.size, :>, 40
    fautes = fichiers.flat_map do |f|
      File.readlines(f).each_with_index.filter_map do |ligne, i|
        code = ligne.chomp.sub(/#(?!\{).*\z/, "")
        trouves = code.scan(V1).reject { |m| AUTORISEES.include?(m) }
        "#{Pathname.new(f).relative_path_from(Rails.root)}:#{i + 1} #{trouves.join(", ")}" if trouves.any?
      end
    end
    assert_empty fautes, "des liens vers une page v1 : passe par Academio::LiensReact"
  end

  test "aucune chaîne de ces fichiers ne pointe vers une page v1 en dur" do
    fichiers = Dir[Rails.root.join("app/serializers/academy_*.rb")] + Dir[Rails.root.join("app/controllers/api/v1/my_academy_*.rb")] +
               [ Rails.root.join("app/models/academio/liens_react.rb").to_s ]
    fautes = fichiers.flat_map do |f|
      File.readlines(f).each_with_index.filter_map do |ligne, i|
        "#{Pathname.new(f).relative_path_from(Rails.root)}:#{i + 1}" if ligne.chomp.sub(/#(?!\{).*\z/, "").match?(%r{"/(?:academio|participant_lists|schedule_entries|projects|administratio)/})
      end
    end
    assert_empty fautes
  end
end
