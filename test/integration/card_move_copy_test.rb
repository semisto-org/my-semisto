require "test_helper"

# #686 (décision Michael 2026-08-18, option A) — une carte déplacée ou copiée
# vers un autre projet atterrit TOUJOURS au Triage du tableau cible : tout
# entre par le Triage, comme chez eux.
class CardMoveCopyTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @source = project_with_table("Départ")
    @target = project_with_table("Arrivée")
    colonne_normale = column_of(@source, "normal")
    @card = Recording.compose!(bucket: @source, creator: @user, parent: colonne_normale,
                               recordable: Card.new(due_on: Date.new(2026, 9, 1)), title: "Carte voyageuse")
    Recording.compose!(bucket: @source, creator: @user, parent: @card,
                       recordable: Todo.new, title: "Sous-tâche embarquée")
  end

  test "move : la carte atterrit au Triage, la descendance suit le bucket" do
    patch move_recording_path(@card), params: { target_project_id: @target.id }
    @card.reload
    assert_equal @target.id, @card.bucket_id
    assert_equal "triage", @card.parent.recordable.kind
    assert_equal @target.id, @card.children.first.bucket_id, "la sous-tâche doit suivre le bucket"
  end

  test "move : une carte TERMINÉE perd sa complétion en entrant au Triage" do
    done = column_of(@source, "done")
    @card.recordable.move_to!(done, actor: @user)
    assert @card.recordable.reload.completed_at.present?

    @card.recordable.reload.recording.reload.move_to_project!(@target, actor: @user)
    assert_nil @card.recordable.reload.completed_at, "sortir de « Terminé » efface la complétion"
  end

  test "copy : carte neuve au Triage, sous-tâches emportées, complétion non copiée" do
    done = column_of(@source, "done")
    @card.recordable.move_to!(done, actor: @user)

    patch copy_recording_path(@card), params: { target_project_id: @target.id }
    assert_response :redirect, response.body[0, 300].to_s
    copie = Recording.where(bucket: @target, recordable_type: "Card").order(:id).last
    assert_equal "Carte voyageuse", copie.title
    assert_equal "triage", copie.parent.recordable.kind
    assert_equal Date.new(2026, 9, 1), copie.recordable.due_on
    assert_equal [ "Sous-tâche embarquée" ], copie.children.where(recordable_type: "Todo").map(&:title)
    assert_nil copie.recordable.completed_at, "une copie est du travail neuf"
    # L'original n'a pas bougé.
    assert_equal @source.id, @card.reload.bucket_id
  end

  test "cible sans tableau : l'outil s'installe et le Triage naît avec lui" do
    nu = Project.create!(hub: @hub, name: "Sans tableau", kind: "circle", creator: @user)
    nu.project_memberships.create!(user: @user)
    @card.move_to_project!(nu, actor: @user)
    assert_equal "triage", @card.reload.parent.recordable.kind
    assert nu.tools.exists?(kind: "card_table")
  end

  # Le titre promettait « Déplacer ET Copier », l'assertion ne regardait que
  # Déplacer : l'entrée Copier de la carte n'était donc protégée par rien, alors
  # que c'est elle qui a coûté le plus de chemin (`COPYABLE_TYPES` + `duplicable?`
  # + le Triage d'atterrissage). Les deux se prouvent maintenant.
  test "le ••• d'une carte offre désormais Déplacer et Copier" do
    get card_path(carte_en_session)
    assert_response :success
    assert_select "[data-testid=spine-move]"
    assert_select "[data-testid=spine-copy]"
    assert @card.movable?, "une carte est déplaçable même si son parent est sa colonne (ISC-134.1)"
    assert @card.copyable?
  end

  # Les deux entrées sont rendues sous `if targets.any?` — la liste des projets
  # d'accueil EXCLUT celui de la carte. Un hub d'un seul projet n'offre donc ni
  # Déplacer ni Copier sur ses cartes. Caractérisé plutôt que corrigé : rendre
  # une carte copiable DANS son propre projet est une décision produit ouverte
  # (Basecamp le permet), pas un correctif que ce lot peut trancher seul.
  test "hub d'un seul projet : le ••• n'offre ni Déplacer ni Copier (caractérisation)" do
    carte = carte_en_session
    Project.accessible_to(@user, @hub).where.not(id: [ @source.id, carte.bucket_id ]).update_all(status: "trashed")
    get card_path(carte)
    assert_response :success
    assert_select "[data-testid=spine-move]", false
    assert_select "[data-testid=spine-copy]", false
  end

  private

  # La page v1 d'une carte n'est servie que pour une session Academy (ailleurs, l'app React la
  # remplace, #292) : une carte de session, avec son tableau, pour les tests qui lisent le •••.
  def carte_en_session
    @carte_en_session ||= begin
      session = project_with_table("Session de départ", kind: "academy")
      Recording.compose!(bucket: session, creator: @user, parent: column_of(session, "normal"),
                         recordable: Card.new, title: "Carte de session")
    end
  end

  def project_with_table(nom, kind: "circle")
    projet = Project.create!(hub: @hub, name: nom, kind: kind, creator: @user)
    projet.project_memberships.create!(user: @user)
    projet.install_tool!(kind: "card_table", creator: @user)
    projet
  end

  def column_of(projet, kind)
    racine = projet.tools.find_by(kind: "card_table").root_recording
    racine.children.detect { |c| c.recordable_type == "CardColumn" && c.recordable.kind == kind }
  end
end
