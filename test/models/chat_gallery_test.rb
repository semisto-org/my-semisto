require "test_helper"

# La galerie de la visionneuse d'un chat : les images partagées dans CE chat,
# dans l'ordre de lecture, et rien d'autre (ni PDF, ni images d'un autre chat).
class ChatGalleryTest < ActiveSupport::TestCase
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    Membership.find_or_create_by!(user: @user, hub: @hub) { |m| m.role = "member" }
    @other_one = users(:two)
    Membership.find_or_create_by!(user: @other_one, hub: @hub) { |m| m.role = "member" }
  end

  test "un salon : ses images, réponses de fil comprises, de la plus ancienne à la plus récente" do
    channel = channel_of("Verger")
    rows = channel.lines
    root = rows.create!(creator: @user, body: "Haie", attachment: fichier("haie.png", "image/png"), created_at: 3.days.ago)
    rows.create!(creator: @user, body: "Offre", attachment: fichier("offre.pdf", "application/pdf"), created_at: 2.days.ago)
    rows.create!(creator: @user, body: "Réponse", thread_parent: root, attachment: fichier("mare.jpg", "image/jpeg"), created_at: 1.day.ago)
    channel_of("Ailleurs").lines.create!(creator: @user, body: "Pas ici", attachment: fichier("ailleurs.png", "image/png"))

    assert_equal %w[haie.png mare.jpg], ChatGallery.pour(channel).map { |a| a.filename.to_s }
  end

  test "la borne garde les plus récentes" do
    channel = channel_of("Verger")
    %w[a b c].each_with_index do |name, i|
      channel.lines.create!(creator: @user, body: name, attachment: fichier("#{name}.png", "image/png"), created_at: (3 - i).days.ago)
    end

    assert_equal %w[b.png c.png], ChatGallery.pour(channel, limite: 2).map { |a| a.filename.to_s }
  end

  test "un message direct : les images de ses messages" do
    conversation = PingConversation.one_on_one(hub: @hub, users: [ @user, @other_one ])
    message = conversation.ping_messages.create!(creator: @user, body: "Photos")
    message.files.attach([ fichier("un.png", "image/png"), fichier("notes.txt", "text/plain"), fichier("deux.png", "image/png") ])

    assert_equal %w[un.png deux.png], ChatGallery.pour(conversation).map { |a| a.filename.to_s }
  end

  private
    def channel_of(name)
      project = Project.create!(hub: @hub, name: name, kind: "circle", creator: @user)
      project.project_memberships.find_or_create_by!(user: @user)
      tool = project.tools.find_by(kind: "campfire") || project.install_tool!(kind: "campfire", name: "Chat", creator: @user)
      tool.root_recording.recordable
    end

    def fichier(name, type)
      { io: StringIO.new("contenu #{name}"), filename: name, content_type: type, identify: false }
    end
end
