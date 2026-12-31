require "test_helper"

# #793 — la garde d'ÉDITION d'un message. Relevé 02-messageboard §« Edit a
# message » : *Only the creator, admins, or owners can edit after posting.*
# Chez nous, `MessagesController#update` ne vérifiait que la VISIBILITÉ :
# n'importe quel membre du projet pouvait réécrire le message d'un autre, et
# aucun écart assumé n'était consigné nulle part.
#
# L'ÉPINGLAGE reste ouvert à tout membre : le relevé ne lui met aucune garde
# (§« Pin a message » ne parle que du plafond de dix). Épingler est un geste
# d'équipe — dire « ceci compte » n'est pas réécrire ce que l'autre a dit.
class MessageEditGuardTest < ActionDispatch::IntegrationTest
  setup do
    @author = users(:two)  # membre simple de Wallonie
    @admin = users(:one)   # admin du hub
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle",
                              access: "all_access", creator: @admin)
    [ @admin, @author ].each { |u| @project.project_memberships.find_or_create_by!(user: u) }
    @board = @project.install_tool!(kind: "message_board", name: "Annonces", creator: @admin).root_recording
    @message = Recording.compose!(bucket: @project, creator: @author, parent: @board,
                                  recordable: Message.new, title: "Salaires 2026")
    @message.recordable.update!(body: "<div>La version d'origine</div>")
    # Un troisième larron : membre du projet, ni auteur ni admin.
    @third_party = User.create!(email_address: "tiers@example.com", full_name: "Tiers Larron", password: "secret123")
    @hub.memberships.create!(user: @third_party, role: "member")
    @project.project_memberships.create!(user: @third_party)
  end

  def auth_for(user)
    token = ApiToken.create!(user: user, hub: @hub, name: "probe-#{user.id}", scopes: %w[projecto])
    { "Authorization" => "Bearer #{token.raw_token}" }
  end

  def connected(user)
    sign_in_as user
    post switch_hub_path(@hub)
  end

  # --- Le modèle : une règle, trois lecteurs ---------------------------------

  test "le prédicat dit oui au créateur, oui à l'admin du hub, non aux autres" do
    assert @message.recordable.editable_by?(@author), "son auteur"
    assert @message.recordable.editable_by?(@admin), "un admin du hub"
    refute @message.recordable.editable_by?(@third_party), "un membre du projet qui n'a rien écrit"
    refute @message.recordable.editable_by?(nil), "personne"
  end

  test "un admin d'un AUTRE hub n'édite rien ici" do
    foreign = User.create!(email_address: "etranger@example.com", full_name: "Étranger", password: "secret123")
    hubs(:catalunya).memberships.create!(user: foreign, role: "admin")
    refute @message.recordable.editable_by?(foreign)
  end

  # --- Le web ----------------------------------------------------------------

  test "l'auteur corrige son message" do
    connected @author
    patch message_path(@message), params: { message: { body: "<div>Corrigée</div>" } }
    assert_redirected_to message_path(@message)
    assert_includes @message.reload.recordable.body.to_s, "Corrigée"
  end

  test "un admin du hub corrige le message d'un autre" do
    connected @admin
    patch message_path(@message), params: { message: { title: "Salaires 2026 (révisé)" } }
    assert_equal "Salaires 2026 (révisé)", @message.reload.title
  end

  test "un membre du projet ne réécrit pas le message d'un autre" do
    connected @third_party
    patch message_path(@message), params: { message: { body: "<div>Détournement</div>" } }
    assert_redirected_to message_path(@message)
    assert_equal I18n.t("flash.messages.not_editable"), flash[:alert]
    assert_includes @message.reload.recordable.body.to_s, "La version d'origine"
  end

  # La garde tient sur les DEUX portes : masquer l'écran sans garder l'écriture
  # laisserait passer un PATCH direct.
  test "l'écran d'édition lui est refusé aussi, pas seulement l'écriture" do
    connected @third_party
    get edit_message_path(@message)
    assert_redirected_to message_path(@message)
    assert_equal I18n.t("flash.messages.not_editable"), flash[:alert]
  end

  # La page du message est celle de l'app React (#293) : elle offre « Modifier » quand la page de l'API porte
  # `edit` (`Message.test.tsx` le lit ainsi), et `edit` suit la même garde que l'écriture.
  test "« Modifier » n'est offert qu'à qui peut modifier : `edit` de la page de l'API" do
    { @third_party => false, @author => true, @admin => true }.each do |user, offered|
      connected user
      get "/api/v1/my/projects/#{@project.id}/messages/#{@message.id}"
      assert_response :success
      assert_equal offered, JSON.parse(response.body).dig("project_message", "edit").present?, user.email_address
    end
  end

  # --- L'épinglage reste un geste d'équipe -----------------------------------

  test "n'importe quel membre épingle le message d'un autre" do
    connected @third_party
    patch pin_message_path(@message)
    assert @message.reload.recordable.pinned?, "épingler n'est pas réécrire"

    patch pin_message_path(@message)
    refute @message.reload.recordable.pinned?
  end

  # --- L'API -----------------------------------------------------------------

  test "l'API refuse la correction d'un message par un tiers" do
    patch "/api/v1/recordings/#{@message.id}", params: { title: "Détournement" }, headers: auth_for(@third_party)
    assert_response :forbidden
    assert_equal "not_editable", JSON.parse(response.body).dig("error", "code")
    assert_equal "Salaires 2026", @message.reload.title
  end

  test "l'API laisse passer l'auteur et l'admin du hub" do
    patch "/api/v1/recordings/#{@message.id}", params: { title: "Par l'auteur" }, headers: auth_for(@author)
    assert_response :success
    assert_equal "Par l'auteur", @message.reload.title

    patch "/api/v1/recordings/#{@message.id}", params: { title: "Par l'admin" }, headers: auth_for(@admin)
    assert_response :success
    assert_equal "Par l'admin", @message.reload.title
  end

  # La garde ne doit pas déborder sur les autres recordables : elle ne porte que
  # les messages (les documents et les cartes sont un autre chantier, cf. PR).
  test "la garde ne touche pas les autres types : un document reste éditable par un membre" do
    vault = @project.install_tool!(kind: "vault", name: "Docs", creator: @admin).root_recording
    doc = Recording.compose!(bucket: @project, creator: @admin, parent: vault,
                             recordable: Document.new, title: "Charte")
    patch "/api/v1/recordings/#{doc.id}", params: { title: "Charte (v2)" }, headers: auth_for(@third_party)
    assert_response :success
  end
end
