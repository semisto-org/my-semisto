# #818 — LA TABLE DE CORRESPONDANCE des Message-ID d'un fil de transfert.
#
# Le sortant était correct (`ForwardReplyMailer` pose In-Reply-To/References et
# un Reply-To qui revient chez nous), mais l'entrant ne refermait pas la boucle :
# `ForwardsMailbox` créait TOUJOURS un nouveau Recording racine sans lire
# In-Reply-To. Un aller-retour de trois messages donnait trois éléments distincts
# dans la boîte, et la discussion se perdait entre eux.
#
# Pourquoi une TABLE et non une colonne `in_reply_to` sur `inbox_forwards` : un
# fil accumule des Message-ID — celui du transfert d'origine, puis un par réponse
# que NOUS émettons. Une personne répond au message qu'elle a sous les yeux, pas
# forcément au premier ; il faut donc pouvoir retrouver le fil depuis N'IMPORTE
# LEQUEL de ses identifiants. Une colonne unique n'en retiendrait qu'un.
class CreateForwardMessageIds < ActiveRecord::Migration[8.1]
  def change
    create_table :forward_message_ids do |t|
      t.references :recording, null: false, foreign_key: true
      t.string :message_id, null: false
      t.timestamps
    end
    # UNIQUE : un Message-ID appartient à un fil et à un seul. L'index sert aussi
    # la lecture, qui est le seul usage chaud (une recherche par email entrant).
    add_index :forward_message_ids, :message_id, unique: true
  end
end
