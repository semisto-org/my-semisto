require "test_helper"

class Legacy::SlackEmojisTest < ActiveSupport::TestCase
  test "les codes de Slack deviennent des émojis, teinte de peau comprise" do
    assert_equal "Merci 😉", Legacy::SlackEmojis.convert_names("Merci :wink:")
    assert_equal "👍👍 🥰 🤩", Legacy::SlackEmojis.convert_names(":+1::+1: :smiling_face_with_3_hearts: :star-struck:")
    assert_equal "👍🏻", Legacy::SlackEmojis.convert_names(":+1::skin-tone-2:")
  end

  test "une heure ou un code inconnu restent tels quels" do
    assert_equal "à 10:30😉", Legacy::SlackEmojis.convert_names("à 10:30:wink:")
    assert_equal "10:00-16:00 :emoji-maison:", Legacy::SlackEmojis.convert_names("10:00-16:00 :emoji-maison:")
  end
end
