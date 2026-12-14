require "test_helper"

# Les quatre rapports de travail (à venir, en retard, sans assigné, par personne)
# passent tous par `Reports::WorkQuery#open_work`, qui additionne les to-dos ET
# les cartes — « Basecamp traite les deux comme du travail », dit son en-tête.
#
# Or `open_cards` appelait `card.card_column`, une association que `Card` n'a
# jamais eue : la colonne se lit sur la SPINE, c'est le parent du recording.
# Résultat : `NoMethodError` dès qu'un seul projet visible contenait UNE carte,
# et les quatre écrans tombaient en 500.
#
# La suite restait verte parce qu'aucune fixture de rapport ne créait de carte.
# Le défaut n'est apparu qu'en ouvrant les écrans pour de vrai, sur une base qui
# en contient. Ces tests posent la carte manquante.
class ReportsWithCardsTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @projet = Project.create!(hub: @hub, name: "Verger", kind: "circle", creator: @user)
    @projet.project_memberships.create!(user: @user)

    @table = @projet.install_tool!(kind: "card_table", name: "Tableau", creator: @user).root_recording
    @colonnes = @table.children.where(recordable_type: "CardColumn").order(:position, :created_at).to_a
  end

  test "les rapports s'ouvrent quand le hub contient une carte" do
    carte("Réparer la serre", @colonnes.first, due_on: Date.current + 2, assignee: @user)

    %i[upcoming_report_path overdue_report_path unassigned_report_path].each do |route|
      get send(route, ancienne: 1)
      assert_response :success, "#{route} tombe dès qu'une carte existe"
    end
  end

  test "une carte à échéance proche apparaît dans « à venir »" do
    carte("Commander les greffons", @colonnes.first, due_on: Date.current + 3, assignee: @user)

    get upcoming_report_path(ancienne: 1)
    assert_match "Commander les greffons", response.body
  end

  test "une carte en retard apparaît dans « en retard »" do
    carte("Bâcher le tas", @colonnes.first, due_on: Date.current - 5, assignee: @user)

    get overdue_report_path(ancienne: 1)
    assert_match "Bâcher le tas", response.body
  end

  test "une carte sans personne apparaît dans « sans assigné »" do
    carte("Personne dessus", @colonnes.first, due_on: Date.current + 1)

    get unassigned_report_path(ancienne: 1)
    assert_match "Personne dessus", response.body
  end

  # La règle métier que la correction devait préserver : une carte arrivée dans
  # la colonne « terminé » n'est plus du travail ouvert (ISC-122 — il n'y a pas
  # de booléen, c'est l'appartenance qui fait foi).
  test "une carte dans la colonne terminée ne compte plus comme du travail" do
    done = @colonnes.find { |c| c.recordable.done? }
    assert done, "le tableau doit avoir une colonne terminée"

    carte("Déjà fait", done, due_on: Date.current + 2, assignee: @user)
    carte("Encore à faire", @colonnes.first, due_on: Date.current + 2, assignee: @user)

    get upcoming_report_path(ancienne: 1)
    assert_match "Encore à faire", response.body
    assert_no_match "Déjà fait", response.body
  end

  private

  def carte(titre, colonne, due_on:, assignee: nil)
    recording = Recording.compose!(bucket: @projet, creator: @user, parent: colonne,
                                   recordable: Card.new(due_on: due_on), title: titre)
    recording.recordable.assignees << assignee if assignee
    recording
  end
end
