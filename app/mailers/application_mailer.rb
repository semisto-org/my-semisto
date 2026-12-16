class ApplicationMailer < ActionMailer::Base
  # Expéditeur réel piloté par l'env (SES ne délivre que depuis une identité
  # vérifiée) ; le fallback ne sert qu'aux environnements sans envoi.
  # Nom affiché « My Semisto » pour tous les emails
  # (retour Michael 2026-12-16 : les emails arrivaient signés « no-reply »).
  default from: -> { ApplicationMailer.app_sender },
          # Copie de supervision (phase de lancement) : CCI globale, coupée en
          # retirant simplement MAIL_BCC_ALL de l'environnement.
          bcc: -> { ENV["MAIL_BCC_ALL"].presence }
  layout "mailer"

  SENDER_NAME = "My Semisto".freeze

  # Toujours « My Semisto » comme nom, même si MAILER_FROM en porte un autre :
  # seule l'adresse vient de l'env.
  def self.app_sender(from = ENV.fetch("MAILER_FROM", "from@example.com"))
    address = begin
      Mail::Address.new(from).address
    rescue Mail::Field::ParseError
      from
    end
    email_address_with_name(address, SENDER_NAME)
  end
  # #886 — le registre de styles du gabarit partagé. Sur TOUS les mailers :
  # le layout l'appelle, donc aucune vue ne peut s'en passer — et aucune n'a
  # à recopier un hex.
  helper MailerStylesHelper

  # Logo Semisto en en-tête de TOUTES les notifications email (retour Michael
  # 2026-07-18). URL absolue (auto-hébergée public/semisto-logo-email.png), dérivée
  # du host mailer : app.semisto.org en prod, localhost en dev/preview.
  before_action :set_brand_logo_url

  # Journal des emails sortants (2026-10-27) : chaque remise au serveur SMTP —
  # réussie ou refusée — laisse une ligne par destinataire dans EmailDelivery,
  # sans le contenu. C'est ce qui permet à un admin de répondre à « je n'ai
  # jamais reçu mon lien ».
  around_deliver :journal_delivery

  protected

  # Décision Michael (2026-09-29) : la copie de supervision (MAIL_BCC_ALL) ne
  # reçoit PAS les emails qui ouvrent une session — code et lien de connexion,
  # réinitialisation de mot de passe, invitation, lien My Semisto. Quiconque lit
  # la boîte de supervision pourrait sinon entrer à la place du destinataire, et
  # sans trace pour lui. Le reste du courrier y part toujours.
  #
  # `bcc: nil` explicite : ActionMailer n'applique un défaut que pour les en-têtes
  # que l'appel ne nomme pas — nommé à nil, il n'y a plus de copie.
  def mail_confidentiel(**headers)
    mail(**headers, bcc: nil)
  end

  private

  # Une action qui renonce (`return` avant `mail`) ne produit rien à remettre :
  # rien à journaliser. L'erreur est relevée telle quelle après coup, pour que le
  # job d'envoi la voie et la rejoue comme avant.
  def journal_delivery
    return yield unless @_mail_was_called

    yield
    EmailDelivery.record!(mailer: self.class.name, action: action_name, recipients: message.to,
                          status: "sent", message_id: message.message_id)
  rescue StandardError => e
    EmailDelivery.record!(mailer: self.class.name, action: action_name, recipients: message.to,
                          status: "failed", error: e)
    raise
  end

  def set_brand_logo_url
    host = ActionMailer::Base.default_url_options[:host].to_s.presence || "localhost"
    scheme = host.start_with?("localhost") ? "http" : "https"
    port = ActionMailer::Base.default_url_options[:port]
    @brand_logo_url = "#{scheme}://#{host}#{port ? ":#{port}" : ''}/semisto-logo-email.png"
  end
end
