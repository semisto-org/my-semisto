require "test_helper"

# #248 — un nouvel outil sans nom explicite prend son titre FR canonique.
class ProjectDefaultToolTitlesTest < ActiveSupport::TestCase
  setup do
    @project = Project.create!(hub: hubs(:wallonie), name: "Jardin IT", kind: "circle", creator: users(:one))
  end

  test "install_tool! names tools in French by default" do
    {
      "message_board" => "Tableau de messages",
      "todoset" => "Tâches",
      "card_table" => "Tableau de cartes",
      "vault" => "Docs et fichiers",
      "campfire" => "Chat",
      "questionnaire" => "Check-ins",
      "inbox" => "Transferts d'e-mails"
    }.each do |kind, expected_title|
      tool = @project.install_tool!(kind: kind, creator: users(:one))
      assert_equal expected_title, tool.root_recording.title, "#{kind} default title"
    end
  end

  test "an explicit name still wins over the French default" do
    tool = @project.install_tool!(kind: "message_board", name: "Annonces Q3", creator: users(:one))
    assert_equal "Annonces Q3", tool.root_recording.title
  end
end
