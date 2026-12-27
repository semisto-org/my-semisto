# ISC-1554→1563 — SE CONNECTER SANS MOT DE PASSE.
#
# Une ligne = une demande « envoie-moi de quoi me connecter ». L'email porte
# DEUX clés vers la même porte :
#
#   · un LIEN (jeton aléatoire de 256 bits) — pour qui ouvre l'email dans le
#     navigateur où il veut être connecté ;
#   · un CODE à 6 chiffres — pour la PWA sur iPhone/iPad : un lien d'email s'y
#     ouvre dans Safari, pas dans l'app installée, et la session atterrirait au
#     mauvais endroit. Le code, lui, se recopie dans l'app.
#
# POURQUOI UNE TABLE, ET PAS `generates_token_for`. Le jeton signé de Rails est
# sans état : il sait expirer, il ne sait ni compter des tentatives ni mourir
# au premier usage sans qu'on lui fabrique une empreinte qui change. Or le code
# à 6 chiffres n'a que 10⁶ valeurs : sans compteur, il se devine. Il fallait
# donc un état de toute façon, et une seule mécanique pour les deux clés vaut
# mieux que deux qui divergent.
#
# CE QUI N'EST JAMAIS EN BASE : le lien et le code en clair. Le lien est rangé
# en SHA-256 (256 bits d'aléa : rien à deviner). Le code, lui, est en HMAC avec
# une clé dérivée de `secret_key_base` et lié au compte — un SHA-256 nu d'un
# code à 6 chiffres se retrouve en un million d'essais hors ligne. Les deux
# secrets naissent dans `LoginCodeDeliveryJob` et partent directement dans
# l'email : ni les arguments du job, ni les journaux ne les voient passer.
#
# CE QUI ÉTEINT UNE DEMANDE (ISC-1558/1559) :
#   · le premier usage, par le lien OU par le code — l'autre clé meurt avec ;
#   · une nouvelle demande — seule la dernière vit ;
#   · une connexion réussie — toutes les demandes encore vivantes du compte ;
#   · EXPIRES_IN (2 h depuis 2026-12-16, à la demande de Michael : 15 min
#     ne laissaient pas le temps à un email lent ou lu plus tard) ;
#   · pour le CODE seulement, MAX_ATTEMPTS essais par demande et
#     MAX_ATTEMPTS_PER_DAY par compte sur 24 h (ISC-1560). Le lien survit à
#     l'épuisement du code : sinon n'importe qui, connaissant l'adresse, tuerait
#     en cinq essais la connexion de la personne qui a bien reçu son email.
#
# À QUI (2026-12-16, une seule porte pour tout le monde) : une demande
# appartient à un compte de l'app (`user`) OU à un membre de l'ASBL qui n'en a
# pas (`member`, voir `Member#signs_in_on_its_own?`), jamais aux deux
# (contrainte `login_codes_one_owner`). Partout ci-dessous, « le compte » est
# ce propriétaire ; les méthodes rendent l'un ou l'autre, et l'appelant ouvre
# la session qui va avec.
class LoginCode < ApplicationRecord
  belongs_to :user, optional: true
  belongs_to :member, optional: true

  def owner = user || member

  EXPIRES_IN = 2.hours
  CODE_LENGTH = 6
  # Essais sur un même code. 5 sur 10⁶ : une chance sur 200 000 par demande, et
  # les demandes elles-mêmes sont plafonnées (MAX_PER_HOUR) et limitées par IP.
  MAX_ATTEMPTS = 5
# Demandes par compte et par heure. Au-delà, rien ne part — et la réponse à
# l'écran reste la même (ISC-1555) : le plafond ne doit rien révéler non plus.
MAX_PER_HOUR = 5
# …et 10 par 24 h (relecture de sécurité, PR #1407). Le plafond horaire seul
# laissait 120 emails par jour vers une même boîte : c'est aussi un
# bombardement, et chaque demande rouvrait 5 essais de code.
MAX_PER_DAY = 10
# LE BUDGET D'ESSAIS EST PAR COMPTE, pas par demande. Sans lui, chaque
# nouvelle demande remettait le compteur à zéro : 5 × 5 = 25 essais par heure
# et par compte, soit environ 16 % par jour de prendre UN compte quelconque en
# pulvérisant sur 300 comptes. Au-delà de 10 essais sur 24 h (toutes demandes
# confondues), le code est refusé ; le LIEN, lui, marche toujours — il prouve
# la possession de la boîte, et 256 bits ne se devinent pas.
MAX_ATTEMPTS_PER_DAY = 10

  # Ce que l'émission rend : la ligne, et les deux secrets EN CLAIR, qui ne
  # vivent que le temps d'écrire l'email.
  Issued = Data.define(:login_code, :token, :code)

  scope :live, -> { where(consumed_at: nil).where(arel_table[:expires_at].gt(Time.current)) }

  class << self
    # Seuls les humains entrent par ici : Nova (et toute IA) n'a pas de boîte
    # mail à elle, et un compte IA ouvert par email serait un compte détourné.
    #
    # Un membre sans compte y a droit s'il a accès à son espace membre.
    def eligible?(owner)
      case owner
      when User then owner.human?
      when Member then owner.signs_in_on_its_own?
      else false
      end
    end

    # Le compte, ou à défaut le membre sans compte, qui porte cette adresse.
    def owner_for_email(email_address)
      User.find_by_any_email(email_address) || Member.signing_in_on_its_own(email_address)
    end

    # Émet une demande pour `user`. `nil` si le compte n'y a pas droit ou si le
    # plafond (horaire ou journalier) est atteint — l'appelant n'envoie alors rien.
    def issue_for(user, sent_to: nil, now: Time.current) # `user` : un User ou un Member
      return nil unless eligible?(user)

      token = SecureRandom.urlsafe_base64(32)
      code = SecureRandom.random_number(10**CODE_LENGTH).to_s.rjust(CODE_LENGTH, "0")

      record = transaction do
        # LE COMPTE D'ABORD VERROUILLÉ (relecture de sécurité, PR #1407). Sans ce
        # verrou, deux demandes simultanées lisaient chacune « sous le plafond, rien
        # de vivant » et créaient chacune leur ligne : deux codes vivants, et un
        # plafond franchi. La seconde attend désormais que la première ait fini.
        user.lock!
        next nil if user.login_codes.where(created_at: (now - 1.hour)..).count >= MAX_PER_HOUR
        next nil if user.login_codes.where(created_at: (now - 24.hours)..).count >= MAX_PER_DAY

        # Seule la dernière demande vit : un vieil email qui traîne ne rouvre rien.
        user.login_codes.live.update_all(expires_at: now, updated_at: now)
        user.login_codes.create!(
          token_digest: digest_token(token),
          code_digest: digest_code(user, code),
          expires_at: now + EXPIRES_IN,
          sent_to: sent_to
        )
      end
      return nil if record.nil?

      Issued.new(login_code: record, token: token, code: code)
    end

    # Lecture SANS effet (ISC-1557) : l'écran du lien s'en sert pour dire « ce
    # lien est bon » ou « il ne l'est plus ». Rien n'est consommé ici — c'est
    # tout l'intérêt : un scanner de messagerie peut suivre le GET cent fois.
    def find_live_by_token(token)
      return nil if token.blank?
      record = live.includes(:user, :member).find_by(token_digest: digest_token(token.to_s))
      record if record && eligible?(record.owner)
    end

    # Le lien : rend l'utilisateur à connecter, ou nil.
    def redeem_token(token, now: Time.current)
      record = find_live_by_token(token)
      record&.consume!(now) ? record.owner : nil
    end

    # Le code : rend l'utilisateur à connecter, ou nil — la même réponse que
    # l'adresse soit inconnue, le code faux, expiré ou épuisé.
    #
    # L'ESSAI EST RÉSERVÉ AVANT D'ÊTRE JUGÉ. `attempts` est incrémenté par un
    # UPDATE conditionnel (`attempts < MAX_ATTEMPTS`) : cent requêtes lancées en
    # même temps obtiennent au plus MAX_ATTEMPTS réservations, là où « lire le
    # compteur, comparer, écrire » en laisserait passer autant qu'on en envoie.
    def redeem_code(email_address, code, now: Time.current)
      user = owner_for_email(email_address) # 2026-10-21 — toutes ses adresses
      return nil unless eligible?(user)

      digits = code.to_s.gsub(/\D/, "")
      record = user.login_codes.live.order(created_at: :desc, id: :desc).first
      return nil if record.nil?

      # Le budget du compte se lit ET se consomme sous verrou de la ligne `users` :
      # deux essais simultanés sur deux demandes différentes ne peuvent pas passer
      # tous les deux sous le plafond.
      reserved = transaction do
        user.lock!
        next 0 if user.login_codes.where(created_at: (now - 24.hours)..).sum(:attempts) >= MAX_ATTEMPTS_PER_DAY

        where(id: record.id).where(attempts: ...MAX_ATTEMPTS)
          .update_all([ "attempts = attempts + 1, updated_at = ?", now ])
      end
      return nil unless reserved == 1
      return nil unless digits.length == CODE_LENGTH
      return nil unless ActiveSupport::SecurityUtils.secure_compare(record.code_digest, digest_code(user, digits))

      record.consume!(now) ? user : nil
    end

    def digest_token(token) = OpenSSL::Digest::SHA256.hexdigest(token)

    # Le code est lié à son propriétaire : un compte garde sa forme d'origine,
    # un membre a son préfixe (les deux tables ont leurs propres identifiants).
    def digest_code(owner, code)
      subject = owner.is_a?(Member) ? "member:#{owner.id}" : owner.id.to_s
      OpenSSL::HMAC.hexdigest("SHA256", code_key, "#{subject}:#{code}")
    end

    private
      def code_key
        @code_key ||= Rails.application.key_generator.generate_key("login_code/code", 32)
      end
  end

  def code_exhausted? = attempts >= MAX_ATTEMPTS

  # Consommation ATOMIQUE : un seul des deux onglets (ou le lien et le code
  # tapés en même temps) gagne. Le gagnant éteint aussi les autres demandes
  # encore vivantes du compte (ISC-1558).
  def consume!(now = Time.current)
    claimed = self.class.where(id: id, consumed_at: nil).where(self.class.arel_table[:expires_at].gt(now))
                  .update_all(consumed_at: now, updated_at: now)
    return false unless claimed == 1

    owner.login_codes.live.where.not(id: id).update_all(expires_at: now, updated_at: now)
    user&.email_proven!(sent_to)
    true
  end
end
