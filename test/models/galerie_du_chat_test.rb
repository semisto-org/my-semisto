require "test_helper"

# La galerie de la visionneuse d'un chat : les images partagées dans CE chat,
# dans l'ordre de lecture, et rien d'autre (ni PDF, ni images d'un autre chat).
class GalerieDuChatTest < ActiveSupport::TestCase
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    Membership.find_or_create_by!(user: @user, hub: @hub) { |m| m.role = "member" }
    @autre = users(:two)
    Membership.find_or_create_by!(user: @autre, hub: @hub) { |m| m.role = "member" }
  end

  test "un salon : ses images, réponses de fil comprises, de la plus ancienne à la plus récente" do
    salon = salon_de("Verger")
    lignes = salon.lines
    racine = lignes.create!(creator: @user, body: "Haie", attachment: fichier("haie.png", "image/png"), created_at: 3.days.ago)
    lignes.create!(creator: @user, body: "Offre", attachment: fichier("offre.pdf", "application/pdf"), created_at: 2.days.ago)
    lignes.create!(creator: @user, body: "Réponse", thread_parent: racine, attachment: fichier("mare.jpg", "image/jpeg"), created_at: 1.day.ago)
    salon_de("Ailleurs").lines.create!(creator: @user, body: "Pas ici", attachment: fichier("ailleurs.png", "image/png"))

    assert_equal %w[haie.png mare.jpg], GalerieDuChat.pour(salon).map { |a| a.filename.to_s }
  end

  test "la borne garde les plus récentes" do
    salon = salon_de("Verger")
    %w[a b c].each_with_index do |nom, i|
      salon.lines.create!(creator: @user, body: nom, attachment: fichier("#{nom}.png", "image/png"), created_at: (3 - i).days.ago)
    end

    assert_equal %w[b.png c.png], GalerieDuChat.pour(salon, limite: 2).map { |a| a.filename.to_s }
  end

  test "un message direct : les images de ses messages" do
    conversation = PingConversation.one_on_one(hub: @hub, users: [ @user, @autre ])
    message = conversation.ping_messages.create!(creator: @user, body: "Photos")
    message.files.attach([ fichier("un.png", "image/png"), fichier("notes.txt", "text/plain"), fichier("deux.png", "image/png") ])

    assert_equal %w[un.png deux.png], GalerieDuChat.pour(conversation).map { |a| a.filename.to_s }
  end

  private
    def salon_de(nom)
      projet = Project.create!(hub: @hub, name: nom, kind: "circle", creator: @user)
      projet.project_memberships.find_or_create_by!(user: @user)
      outil = projet.tools.find_by(kind: "campfire") || projet.install_tool!(kind: "campfire", name: "Chat", creator: @user)
      outil.root_recording.recordable
    end

    def fichier(nom, type)
      { io: StringIO.new("contenu #{nom}"), filename: nom, content_type: type, identify: false }
    end
end
