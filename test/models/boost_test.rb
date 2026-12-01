require "test_helper"

class BoostTest < ActiveSupport::TestCase
  setup do
    @user = users(:one)
    @project = Project.create!(hub: hubs(:wallonie), name: "P", kind: "circle", creator: @user)
    board = @project.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
    @message = Recording.compose!(bucket: @project, creator: @user, parent: board, recordable: Message.new, title: "M")
  end

  # ISC-184 — le contenu n'est PAS une énumération : n'importe quel emoji passe,
  # y compris hors de la bande rapide (c'est ce que pose le picker du système).
  test "any emoji is accepted, inside or outside the quick strip (ISC-184)" do
    Boost::QUICK.each do |emoji|
      assert Boost.new(boostable: @message, booster: @user, content: emoji).valid?, "#{emoji} devrait être accepté"
    end
    [ "🦔", "🫧", "🇧🇪", "👩🏽‍🌾", "bravo" ].each do |content|
      assert Boost.new(boostable: @message, booster: @user, content: content).valid?, "#{content} devrait être accepté"
    end
  end

  # ISC-185 — le plafond de 16 caractères ne régresse pas, et il est posé au MODÈLE
  # (donc valable pour l'API comme pour le formulaire).
  test "content is capped at 16 characters and required (ISC-185)" do
    assert Boost.new(boostable: @message, booster: @user, content: "A" * Boost::MAX_LENGTH).valid?
    assert_not Boost.new(boostable: @message, booster: @user, content: "A" * (Boost::MAX_LENGTH + 1)).valid?
    assert_not Boost.new(boostable: @message, booster: @user, content: "").valid?
    assert_not Boost.new(boostable: @message, booster: @user, content: nil).valid?
  end

  # ISC-186 — on ne retire que son propre boost.
  test "only the booster can remove their own boost (ISC-186)" do
    boost = @message.boost!(booster: @user, content: "🔥")
    assert boost.removable_by?(@user)
    assert_not boost.removable_by?(users(:two))
    assert_not boost.removable_by?(nil)
  end

  test "the quick strip is a shared vocabulary, not a per-screen literal (ISC-184)" do
    assert_operator Boost::QUICK.size, :>=, 8, "la bande doit proposer « quelques » emoji fréquents"
    assert_equal Boost::QUICK.uniq, Boost::QUICK
    assert Boost::QUICK.frozen?
  end
end
