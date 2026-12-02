require "test_helper"

# La websocket s'ouvre avec la session de l'écran (le cookie signé), comme
# toute requête ; sans session valide, elle est refusée avant tout abonnement.
class ApplicationCable::ConnectionTest < ActionCable::Connection::TestCase
  test "une session valide identifie la personne" do
    session = users(:one).sessions.create!(user_agent: "test", ip_address: "127.0.0.1")
    cookies.signed[:session_id] = session.id
    connect
    assert_equal users(:one), connection.current_user
  end

  test "sans session, ou avec une session inconnue : refus" do
    assert_reject_connection { connect }
    cookies.signed[:session_id] = 0
    assert_reject_connection { connect }
  end
end
