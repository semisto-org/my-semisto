# LE MCP DE TERRANOVA, CÔTÉ CONNEXION (OAuth 2.1 + PKCE).
#
# Un client MCP comme Claude ouvre la porte en trois temps : il s'enregistre
# (sans état — son `client_id` est signé, cf. `Oauth::Client`), la personne
# consent dans Terranova, puis le client échange un CODE contre un jeton. Ce
# code est la seule chose à retenir entre les deux derniers temps : à usage
# unique, dix minutes, lié au client, à l'adresse de retour et au défi PKCE.
# Le jeton délivré, lui, est un `ApiToken` ordinaire — même révocation, même
# page « Jetons API ».
class CreateOauthAuthorizationCodes < ActiveRecord::Migration[8.1]
  def change
    create_table :oauth_authorization_codes do |t|
      t.string :code_digest, null: false, index: { unique: true }
      t.references :user, null: false, foreign_key: true
      t.references :hub, null: false, foreign_key: true
      t.text :client_id, null: false
      t.string :client_name
      t.text :redirect_uri, null: false
      t.string :code_challenge, null: false
      t.datetime :expires_at, null: false
      t.datetime :used_at
      t.timestamps
    end
  end
end
