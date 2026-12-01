require "test_helper"

# #822 — ⌘J propose ce que J'AI OUVERT, pas ce qui a bougé dans le hub.
#
# Avant : `empty_jump` rendait quatre listes vides — il fallait taper pour voir
# quoi que ce soit — et `build_jump` construisait ses « récents » sur
# `updated_at`, c'est-à-dire sur la fraîcheur GLOBALE du contenu. Un élément
# modifié par quelqu'un d'autre passait donc devant celui que je venais
# d'ouvrir.
class JumpRecentsTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    @projet = Project.create!(hub: @hub, name: "Verger conservatoire", kind: "circle",
                              access: "all_access", creator: @user)
    @projet.project_memberships.find_or_create_by!(user: @user)
    @docs = @projet.install_tool!(kind: "vault", name: "Docs", creator: @user).root_recording
    @a = Recording.compose!(bucket: @projet, creator: @user, parent: @docs,
                            recordable: Document.new, title: "Plan de semis")
    @b = Recording.compose!(bucket: @projet, creator: @user, parent: @docs,
                            recordable: Document.new, title: "Budget pépinière")
    sign_in_as @user
    post switch_hub_path(@hub)
  end

  def jump(q = nil)
    get search_path(mode: "jump", q: q)
    assert_response :success
    response.body
  end

  test "ouvrir un élément laisse une trace ; le jump vide la propose" do
    assert_difference "RecordingVisit.count", 1 do
      get document_path(@a)
    end
    corps = jump
    assert_includes corps, "Plan de semis", "le jump ouvert sans saisie doit proposer mes récents"
  end

  test "l'ordre est celui de MA consultation, le plus récent d'abord" do
    get document_path(@b)
    travel 2.minutes do
      get document_path(@a)
    end

    ids = RecordingVisit.where(user: @user).order(visited_at: :desc).pluck(:recording_id)
    assert_equal [ @a.id, @b.id ], ids, "le dernier ouvert passe devant"

    corps = jump
    assert_operator corps.index("Plan de semis"), :<, corps.index("Budget pépinière")
  end

  test "MODIFIER un élément ne compte pas comme l'avoir consulté" do
    # La nuance qui fait toute l'issue : ⌘J doit proposer ce qu'on a OUVERT.
    assert_no_difference "RecordingVisit.count" do
      patch document_path(@a), params: { document: { body: "<div>touché</div>" } }
    end
  end

  test "un élément devenu invisible disparaît du jump — une trace n'est pas un droit" do
    get document_path(@a)
    assert_includes jump, "Plan de semis"

    @a.update!(status: "trashed", trashed_at: Time.current)
    refute_includes jump, "Plan de semis",
      "un élément corbeillé reste dans mon journal mais ne doit PLUS apparaître"
  end

  test "un récent qui correspond à la saisie passe devant les autres" do
    get document_path(@b) # « Budget pépinière », consulté
    corps = jump("é")     # les deux titres contiennent « é »
    assert_operator corps.index("Budget pépinière"), :<, corps.index("Plan de semis"),
      "entre deux titres qui matchent, celui que je connais vient d'abord"
  end

  test "le jump ouvert sans saisie n'offre pas de recherche à terme vide" do
    get document_path(@a)
    refute_includes jump, "data-testid=\"search-for-this\"",
      "« Chercher ceci » sans terme mène à une recherche vide"
    assert_includes jump("Plan"), "data-testid=\"search-for-this\"",
      "mais il reste dès qu'on tape"
  end

  test "un récent mène à L'ÉLÉMENT, pas à son projet" do
    get document_path(@a)
    assert_includes jump, document_path(@a),
      "proposer « ce que tu as ouvert » et atterrir sur le projet ferait la moitié du chemin"
  end
end
