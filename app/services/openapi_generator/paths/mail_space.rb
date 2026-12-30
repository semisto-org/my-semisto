class OpenapiGenerator
  module Paths
    # The Mail space (2026-12-23): the shared Google Workspace mailboxes of a hub.
    module MailSpace
      ADMIN = "Hub ADMINS only (403 forbidden), scope `projecto`.".freeze
      SCREEN = "A gesture of the screen: a Bearer token gets 403 screen_only, an impersonated session 403 impersonation_refused.".freeze
      MAILBOX = "{id, email_address, name, color (plum, lime, red, amber, blue, green), status (pending: waiting for an admin to confirm the address; " \
                "active; access_lost: Google no longer accepts the access, reconnect; disconnected), connected_by, synced_at, " \
                "import {finished, count, total} (conversations of the history already copied)}".freeze
      ID = { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } }.freeze
      MAILBOX_ID = ID.merge("name" => "mailbox_id").freeze

      def self.query(name, description)
        { "name" => name, "in" => "query", "required" => false, "description" => description, "schema" => { "type" => "string" } }
      end

      # Of the view search, one at least: all said of one and the same email.
      SEARCH = [
        query("q", "in a search: the beginning of each word"), query("from", "in a search: the address of who wrote"), query("since", "in a search: from this day on, 2026-12-24"),
        query("through", "in a search: until this day, included"), query("files", "in a search: 1 for the emails that carry a file")
      ].freeze

      LENS = "Mail lens of the hub (403 insufficient_scope), scope `mail`; it opens all the shared mailboxes of the hub, and the caller's own (not in an impersonated session).".freeze
      ROW = "{id, subject, snippet, status (to_handle, waiting, done), waiting_until, scheduled_at (an email leaves then), correspondent {name, email}, mailbox {id, name, color, email_address, personal}, " \
            "assignee {id, name, short_name}, messages_count, has_attachments, moving (its emails are on their way to that mailbox), at, newsletter (id of the letter it is an issue of, or null), unread (for the caller), comments_count, bookmarked (by the caller), " \
            "bin (in the trash: {as (trash, spam), at, by (null: from Gmail), erased_at (Gmail erases it then)}, or null)}".freeze
      INVITATION = "{id, title, location, video_url, starts_at, ends_at (of the next date, for a series), all_day, repeats (null, or {freq (daily, weekly, monthly, yearly), interval}), cancelled, past, " \
                   "organizer {name, email}, answer (null, accepted, tentative, declined), answered_by, answerable, event_url (the event of our own agenda it is about, or null)}".freeze
      MESSAGE = "{id, outgoing, at, from {name, email}, to [{name, email}], cc, bcc (hidden from the others: of the emails we sent), author (the colleague who wrote it from My Semisto), excerpt, " \
                "attachments [{id, filename, content_type, byte_size, url}], invitations [#{INVITATION}], body ({html}: a whole document cleaned on the server, to be shown in a sandboxed " \
                "frame; or {text, quoted}; null when left out)}".freeze

      COMMENT = "{id, body, at, edited, mine, nova (she wrote it), thinking (her answer is on its way), author}".freeze

      DELIVERY = "{id, status (scheduled: leaves at the hour chosen, send_at; queued: leaves at send_at; sending; sent; held: someone wrote in the conversation meanwhile; failed; cancelled), " \
                 "problem (not_sent, unsure: Google never answered, access_lost, refused, original_gone: the email it forwards), mine, author, mailbox_id, conversation_id, review (null, or {id, turn} of the review it comes out of), draft (null, or {id, version} of the draft it comes out of), forward (null, or {message_id, conversation_id} of the email it carries to someone else), to, cc, bcc, subject, body, " \
                 "then (done, waiting), waiting_until, send_at, files [{filename, byte_size, picture_url (null unless the text can show it), signed_id (for the author)}]}".freeze

      REVIEW = "{id, status (asked: the reviewer reads it; approved: its author sends it; taken_back: its author writes again), turn (one more each time it changes hands), " \
               "held (it is the caller's turn to write in it), author, reviewer, note, at, mailbox_id, conversation_id (null: a new email), to, cc, bcc, subject, body, " \
               "before (null, or what it was when the review was asked: {to, cc, bcc, subject, body, files [filename]}), files [{filename, byte_size, picture_url (null unless the text can show it), signed_id (when held)}]}".freeze
      DRAFT = "{id, source (claude: left here through the API; gmail: a draft of the mailbox's Gmail, both sides follow each other), version (one more each time it changes), " \
              "gmail_only (null, or why it can only be finished in Gmail: too_large), author (whom Claude wrote it for), at, mailbox_id, conversation_id (null: a new email), " \
              "to, cc, bcc, subject, body, files [{filename, byte_size, picture_url (null unless the text can show it), signed_id}], url (where a person reads it again, sends it or throws it away)}".freeze
      WRITTEN = "to [{name, email}], cc, bcc (hidden recipients), subject, body (light Markdown, the only formatting there is: **bold**, *italic*, [words](https://address), lines starting with - or 1. for lists, 3 spaces for a sub-list; no headings; a URL on its own becomes a link; ![photo.jpg](attached 480) shows the picture of `files` with that name, 480 pixels wide), files [signed_id]".freeze

      def self.paths = settings.merge(reviews).merge(drafts).merge(space)

      def self.reviews
        opened = "Returns {review #{REVIEW}, comments [#{COMMENT}] (of a new email; an answer is discussed in its conversation)}"
        {
          "/mail/reviews" => { "post" => {
            "summary" => "Give a colleague an email to read before it leaves. Body: {conversation_id to answer, or mailbox_id for a new one, reviewer_id, note, #{WRITTEN}, draft_id and draft_version (it comes out of a draft), forward_message_id (instead of a conversation or a mailbox: forward this email from its own mailbox, in a new conversation; it is quoted whole under body, which may be empty, and its files go in files)}. 201. #{opened}. " \
                         "409 draft_changed, gone, in_review, being_moved, 422 invalid_reviewer, empty_body, invalid_address, too_many_recipients, too_large, personal_mailbox. It then leaves by " \
                         "POST /mail/deliveries with its review_id. #{SCREEN} #{LENS}"
          } },
          "/mail/reviews/{id}" => {
            "get" => { "summary" => "One email being read. #{opened}. A Bearer token gets 403 screen_only. #{LENS}", "parameters" => [ ID ] },
            "delete" => { "summary" => "Give it up, for its author: the email and its comments are gone. 204. 409 not_your_turn. #{SCREEN} #{LENS}", "parameters" => [ ID ] }
          },
          "/mail/reviews/{id}/ask" => { "post" => {
            "summary" => "Have it read again, for its author. Body: {reviewer_id, note, #{WRITTEN}}. #{opened}. 409 not_your_turn. #{SCREEN} #{LENS}", "parameters" => [ ID ]
          } },
          "/mail/reviews/{id}/approve" => { "post" => {
            "summary" => "The reviewer agrees, with their corrections: its author is told and sends it. Body: {#{WRITTEN}}. #{opened}. 409 not_your_turn. #{SCREEN} #{LENS}", "parameters" => [ ID ]
          } },
          "/mail/reviews/{id}/take-back" => { "post" => {
            "summary" => "Its author writes in it again, without waiting. #{opened}. 403 not_yours, 409 not_your_turn. #{SCREEN} #{LENS}", "parameters" => [ ID ]
          } },
          "/mail/reviews/{id}/seen" => { "put" => {
            "summary" => "The caller has opened it: {notifications_read}. #{SCREEN} #{LENS}", "parameters" => [ ID ]
          } },
          "/mail/reviews/{review_id}/comments" => { "post" => {
            "summary" => "Comment a new email being read. Body: {body}. 201 {comment #{COMMENT}}. 422 invalid_body, 403 impersonation_refused. #{LENS}",
            "parameters" => [ ID.merge("name" => "review_id") ]
          } }
        }
      end

      def self.drafts
        {
          "/mail/drafts" => {
            "get" => { "summary" => "The email drafts that wait for a person, in every mailbox the caller opens: {drafts [#{DRAFT}]}. #{LENS}" },
            "post" => {
              "summary" => "Write an email DRAFT (brouillon d'email), for the caller to read again. NOTHING IS SENT: only a person sends it, from My Semisto; give them its `url`. " \
                           "Body: {conversation_id to answer a conversation, or mailbox_id (see GET /mail, the shared mailboxes or the caller's own) for a new email, #{WRITTEN}}. " \
                           "For an answer, to and cc default to whoever a reply goes to, and the subject is that of the conversation. Sign with the signature of the person (GET /mail/signature), or their first name when they have none. " \
                           "Files: signed_id from POST /direct_uploads. 201 {draft #{DRAFT}}. 409 being_moved, 422 empty_body, invalid_address, too_many_recipients, too_large, newsletter, " \
                           "403 impersonation_refused. #{LENS}"
            }
          },
          "/mail/drafts/{id}" => {
            "get" => { "summary" => "One email draft: {draft #{DRAFT}}. 404 once it was sent or thrown away. #{LENS}", "parameters" => [ ID ] },
            "patch" => {
              "summary" => "Change an email draft; only what is given changes. Body: {version (the one that is changed; a session must give it), mailbox_id (of a new email), #{WRITTEN}}. Returns {draft}. " \
                           "A Bearer token changes only the drafts Claude wrote for the caller (403 not_yours). 409 draft_changed (someone changed it meanwhile: read it again), gone, " \
                           "422 finish_in_gmail. #{LENS}", "parameters" => [ ID ]
            },
            "delete" => { "summary" => "Throw it away, in Gmail too when it comes from there. 204. 409 gone. #{SCREEN} #{LENS}", "parameters" => [ ID ] }
          },
          "/mail/drafts/{id}/restore" => { "post" => {
            "summary" => "Bring back a draft thrown away a few seconds ago: {draft}. 404 when it is too late. #{SCREEN} #{LENS}", "parameters" => [ ID ]
          } }
        }
      end

      def self.space
        {
          "/mail" => { "get" => {
            "summary" => "The Mail space: mail {me, counts {mine, unassigned, newsletters (new issues the caller has not read), reviews (emails to read or read, whose next step is the caller's)}, mailboxes [{id, name, color, email_address, status, to_handle, importing, personal}], personal {can_connect, mailbox (the caller's own, which nobody else sees, or null)}, " \
                         "people [{id, name, short_name, signature (light Markdown; null: they sign with their first name)}] (who can be assigned), nova (whom to call in a comment, or null), stopped [#{DELIVERY}] (what the caller wrote and did not leave), reviews [#{REVIEW}] (those the caller asked for or was asked), drafts [#{DRAFT}], scheduled [{…}] (the same, for the emails that wait for their hour, whoever wrote them)}. #{LENS}"
          } },
          "/mail/sync" => { "post" => { "summary" => "Ask Gmail what is new, at most every 15 seconds per mailbox. 202. #{LENS}" } },
          "/mail/personal-mailbox/authorization" => { "post" => {
            "summary" => "Connect the caller's own mailbox, or reconnect it: {url}, Google's sign-in, where the screen then goes. One per person and per hub. " \
                         "422 google_not_configured. #{SCREEN} #{LENS}"
          } },
          "/mail/personal-mailbox" => { "delete" => {
            "summary" => "Take the caller's own mailbox away: the copy of its emails is erased, nothing changes in Gmail, what was shared stays with the team. " \
                         "204. 409 being_moved. #{SCREEN} #{LENS}"
          } },
          "/mail/batch" => { "post" => {
            "summary" => "The same change on several conversations (100 at most). Body: {conversation_ids, and any of assignee_id (null: nobody), status (to_handle, done), " \
                         "mailbox_id (move them there), undo_transfer (true: take back their last transfer), bin (trash or spam: throw them away)}, or restore (true: take them out of the trash). Returns {done [id], refused [{id, code (gone, being_moved, " \
                         "being_answered, same_mailbox, mailbox_inactive, not_moved)}]}. 422 too_many, invalid_status. #{SCREEN} #{LENS}"
          } },
          "/mail/conversations" => { "get" => {
            "summary" => "One page of conversations, newest first: {conversations [#{ROW}], next (to pass as `before`)}. #{LENS}",
            "parameters" => [
              query("view", "mine (default), unassigned, mailbox, newsletters, sent (every conversation we wrote in), search or bin (what was thrown away in the last thirty days, latest first)"),
              query("status", "to_handle (default), waiting or done; ignored by newsletters, sent, search and bin"),
              query("spam", "for the view bin: 1 for the spam, what was deleted otherwise"),
              query("commented", "for the view newsletters: 1 for the issues the team has commented"), query("newsletter_id", "for the view newsletters: one letter"),
              query("mailbox_id", "for the view mailbox; in a search, only what it holds"), *SEARCH, query("before", "the `next` of the previous page")
            ]
          } },
          "/mail/conversations/{id}" => {
            "get" => { "summary" => "A conversation and its emails, oldest first (from the trash: conversation, messages and comments alone, a spam in plain text without its files): {conversation #{ROW}, messages [#{MESSAGE}], reply {to, cc} (who an answer goes to), " \
                                    "presences [{id, name, short_name, writing}] (who else has it open), deliveries [#{DELIVERY}] (answers on their way or stopped), " \
                                    "comments [#{COMMENT}] (what the team says to itself, oldest first), nova_draft (null, or the answer Nova prepares: {id, status (working, ready, failed), body, sources [academy, exchanges, comments, templates, knowledge]}), review (null, or #{REVIEW}), drafts [#{DRAFT}] (answers that wait for a person), transfers [{id, status (moving, done, failed), at, author, from, to (null: a personal mailbox)}], forwards [{id, message_id (the email that was carried), conversation_id (the one it opened), at, author, to, cc, bcc}], newsletter (null, or the letter it is an issue of: {id, name, issues, since, " \
                                    "received_in [mailbox name], filed {at, by}, unsubscribe [{mailbox, way (automatic, page), url}], unsubscribed {at, by}}), strangers [email] (who wrote here and has no contact card; empty without the Contacts lens), tasks [{id, title, done, url, place, at, author}] (created from it, and that you may open)}. Only the last 3 come with their body. #{LENS}",
                       "parameters" => [ ID ] },
            "patch" => { "summary" => "Assign it or change its status. Body: {assignee_id (null: nobody), status, waiting_until (a future day, for waiting)}. " \
                                      "« done » archives the thread in Gmail, leaving it puts it back in the inbox. Returns {conversation}. 422 invalid_date. #{LENS}",
                         "parameters" => [ ID ] }
          },
          "/mail/conversations/{id}/read" => {
            "put" => { "summary" => "Mark it read, for the caller only. #{LENS}", "parameters" => [ ID ] },
            "delete" => { "summary" => "Mark it unread, for the caller only. #{LENS}", "parameters" => [ ID ] }
          },
          "/mail/conversations/{id}/presence" => {
            "put" => { "summary" => "Say the caller has it open, every ten seconds. Body: {writing}. Returns {presences, notifications_read (how many of " \
                                    "the caller's notifications about it are now read)}. #{LENS}", "parameters" => [ ID ] },
            "delete" => { "summary" => "The caller has left it. #{LENS}", "parameters" => [ ID ] }
          },
          "/mail/conversations/{id}/bookmark" => {
            "post" => { "summary" => "Bookmark it (idempotent), for the caller only; listed by GET /my/bookmarks. 201 {bookmarked}. 403 impersonation_refused. #{LENS}", "parameters" => [ ID ] },
            "delete" => { "summary" => "Remove YOUR bookmark. 200 {bookmarked}. #{LENS}", "parameters" => [ ID ] }
          },
          "/mail/conversations/{id}/comments" => { "post" => {
            "summary" => "Comment an email for the team; nobody outside reads it. Body: {body (plain text; « @First name » calls someone who has the lens, « @Nova » asks her: her comment comes next)}. " \
                         "201 {comment #{COMMENT}}. 422 invalid_body, 403 impersonation_refused. #{LENS}",
            "parameters" => [ ID ]
          } },
          "/mail/conversations/{id}/nova-draft" => {
            "post" => { "summary" => "Ask Nova for an answer; she never sends. In a personal mailbox, its owner alone. Body: {notes (what is already in the editor)}. 202 {nova_draft {id, status, body, sources}}, then " \
                                     "read in the conversation. 503 nova_unavailable. #{SCREEN} #{LENS}", "parameters" => [ ID ] },
            "delete" => { "summary" => "Drop what she prepared. 204. #{SCREEN} #{LENS}", "parameters" => [ ID ] }
          },
          "/mail/conversations/{id}/transfer" => { "post" => {
            "summary" => "Move it to another mailbox, in Gmail too: its emails are placed there as they are, then go to the trash of the first one; nobody " \
                         "outside is told. Body: {mailbox_id, assignee_id (null: nobody; left out: unchanged)}. Returns {conversation}. 409 being_moved or " \
                         "being_answered, 422 same_mailbox or mailbox_inactive. #{SCREEN} #{LENS}",
            "parameters" => [ ID ]
          } },
          "/mail/conversations/{id}/bin" => {
            "post" => { "summary" => "Throw it away, in Gmail too a few seconds later: it leaves every list and stays thirty days in the trash. Body: {as (trash, the default, or spam)}. " \
                                     "Returns {conversation}. 409 being_moved or being_answered, 422 email_scheduled, in_review, mailbox_inactive or invalid_bin. #{SCREEN} #{LENS}", "parameters" => [ ID ] },
            "delete" => { "summary" => "Out of the trash or the spam, back in its mailbox with the status it had: {conversation}. 422 mailbox_inactive. #{SCREEN} #{LENS}", "parameters" => [ ID ] }
          },
          "/mail/conversations/{id}/newsletter" => {
            "get" => { "summary" => "What filing it under « Newsletters » would do: {newsletter {name, by (list: recognised by its list; sender: by its address), sender, " \
                                    "issues, mailboxes [{name, issues}]}}. 422 not_received or ours. #{LENS}", "parameters" => [ ID ] },
            "post" => { "summary" => "File the letter it belongs to: its issues, past and next, leave the mailboxes of the team, whichever receives them, and are " \
                                     "archived in Gmail under the label « Newsletters ». Returns {newsletter {id, name, issues}}. 422 not_received or ours, " \
                                     "409 being_moved. #{SCREEN} #{LENS}", "parameters" => [ ID ] }
          },
          "/mail/task-places" => { "get" => {
            "summary" => "Where a task created from an email may go: {places [{value, name, kind (mine: a reminder to oneself, collective: a list of the hub's tasks, project)}]}. #{LENS}"
          } },
          "/mail/task-people" => { "get" => {
            "summary" => "Who may be given a task there: {people [{id, name}]}, empty for a reminder. 422 place_refused. #{LENS}", "parameters" => [ query("place", "a value of /mail/task-places") ]
          } },
          "/mail/conversations/{id}/tasks" => { "post" => {
            "summary" => "Create a task from it; its details lead back to the conversation. Body: {title, place, due_on, assignee_id}. 201 {task {id, title, done, url, place, at, author}}. " \
                         "422 title_missing, place_refused, not_a_member. #{SCREEN} #{LENS}", "parameters" => [ ID ]
          } },
          "/mail/filing-places" => { "get" => {
            "summary" => "Where an email's file may be copied: {places [{value, name (null: the root of the Bibliothèque), kind (library, project)}]}. #{LENS}"
          } },
          "/mail/attachments/{id}/file" => { "post" => {
            "summary" => "Copy an email's file there. Body: {place}. 201 {file {id, title}}. 404 attachment_gone, 422 place_refused or too_large, 502 gmail_unavailable. #{SCREEN} #{LENS}",
            "parameters" => [ ID ]
          } },
          "/mail/correspondent" => { "get" => {
            "summary" => "Who writes to us: {correspondent {email, contact (null, or {id, name, organisation, emails, phone, place, related [{id, name}], tags}), can_create, " \
                         "registrations [{id, name, url, from, to, status, due_cents}] (null without the Academy lens), projects [{id, name}] (the designs they hold; contact, can_create and " \
                         "projects need the Contacts lens), exchanges {total, latest [#{ROW}]}}}. #{LENS}",
            "parameters" => [ query("email", "their address"), query("except", "the conversation one is reading, left out of the exchanges") ]
          } },
          "/mail/messages/{id}/contact-draft" => { "get" => {
            "summary" => "What an email says of its author, to begin a card: {contact_draft {email, first_name, last_name, organisation, phone, city, likely [{id, name, email}] (cards with the same name)}}. " \
                         "Contacts lens too. #{LENS}", "parameters" => [ ID ]
          } },
          "/mail/contacts" => { "post" => {
            "summary" => "Create the card. Body: {first_name, last_name, email, organisation (found by its name, or created), phone, city}. Without a first or last name, the card is the organisation's. " \
                         "201 {contact {id, name}}. 422 name_missing, invalid_email, email_taken. Contacts lens too. #{SCREEN} #{LENS}"
          } },
          "/mail/contacts/{id}/emails" => { "post" => {
            "summary" => "Add an address to a card. Body: {email}. Returns {contact {id, name}}. 422 email_taken. Contacts lens too. #{SCREEN} #{LENS}", "parameters" => [ ID ]
          } },
          "/mail/mailboxes/{mailbox_id}/templates" => {
            "get" => { "summary" => "The texts this mailbox reuses, by name: {templates [{id, name, body ({prénom} stands for the first name of the person one writes to)}]}. #{LENS}",
                       "parameters" => [ MAILBOX_ID ] },
            "post" => { "summary" => "Add one. Body: {name, body (light Markdown, as in an email)}. 201 {template}. 422 invalid_template. #{SCREEN} #{LENS}", "parameters" => [ MAILBOX_ID ] }
          },
          "/mail/templates/{id}" => {
            "patch" => { "summary" => "Correct one, for everyone who opens the mailbox. Body: {name, body}. Returns {template}. 422 invalid_template. #{SCREEN} #{LENS}", "parameters" => [ ID ] },
            "delete" => { "summary" => "Take one away. 204. #{SCREEN} #{LENS}", "parameters" => [ ID ] }
          },
          "/mail/newsletters" => { "get" => { "summary" => "The letters filed, by name: {newsletters [{id, name, issues}]}. #{LENS}" } },
          "/mail/newsletters/{id}" => { "delete" => {
            "summary" => "It is not a newsletter: its issues go back to their mailbox, with the status and the assignee they had. Returns {restored}. #{SCREEN} #{LENS}",
            "parameters" => [ ID ]
          } },
          "/mail/newsletters/{id}/unsubscribe" => { "post" => {
            "summary" => "Leave the list, for every mailbox that receives it and whose emails allow it. Returns {left [mailbox name], pages [{mailbox, url}] " \
                         "(to open by hand), unsubscribed}. 502 unsubscribe_refused. #{SCREEN} #{LENS}", "parameters" => [ ID ]
          } },
          "/mail/comments/{id}" => {
            "patch" => { "summary" => "Correct one's own comment. Body: {body}. Returns {comment}. 403 not_yours, 422 invalid_body. #{LENS}", "parameters" => [ ID ] },
            "delete" => { "summary" => "Remove one's own comment. 204, 403 not_yours. #{LENS}", "parameters" => [ ID ] }
          },
          "/mail/signature" => {
            "get" => { "summary" => "What the caller signs their emails with, whatever the mailbox: {signature (light Markdown, or null: their first name), suggestion (name, phone and site we know)}. #{LENS}" },
            "patch" => { "summary" => "Change it. Body: {body (light Markdown, 2000 characters; empty: back to the first name)}. Returns {signature}. 422 invalid_signature, 403 impersonation_refused. #{SCREEN} #{LENS}" }
          },
          "/mail/recipients" => { "get" => {
            "summary" => "People already written with whose name or address holds `q` (2 letters at least): {recipients [{name, email}]}. #{LENS}",
            "parameters" => [ query("q", "part of a name or of an address") ]
          } },
          "/mail/senders" => { "get" => {
            "summary" => "Who wrote the emails a search finds, latest first, to choose its `from`: {senders [{name, email}]}. #{LENS}",
            "parameters" => [ query("sender", "part of their name or address"), query("mailbox_id", "only what it holds"), *SEARCH.reject { |p| p["name"] == "from" } ]
          } },
          "/mail/deliveries" => { "post" => {
            "summary" => "Send an email from a shared mailbox; it leaves after ten seconds. Body: {conversation_id and seen_message_id (the latest email the author " \
                         "has read) to answer, or mailbox_id and subject for a new one, to [{name, email}], cc, bcc (hidden recipients), body (light Markdown: **bold**, *italic*, [words](https://address), - and 1. for lists, ![photo.jpg](attached 480) for a picture of `files`), files [signed_id of " \
                         "POST /direct_uploads], then (done, waiting), waiting_until, send_at (« 2027-01-04T08:00 », an hour in Brussels: leaves then, unless someone writes in the conversation before), review_id (it comes out of a review, whose turn is the caller's), draft_id and draft_version (it comes out of a draft)}. 201 {delivery #{DELIVERY}}. 409 newer_message, being_answered, already_scheduled, being_moved, draft_changed, gone or not_your_turn, 422 no_recipient, " \
                         "invalid_address, too_many_recipients, empty_body, too_large, invalid_date, invalid_hour, mailbox_inactive. #{SCREEN} #{LENS}"
          } },
          "/mail/deliveries/{id}" => { "delete" => {
            "summary" => "Take back one's own email before it leaves, or once it was stopped: {delivery}, to go on writing it. 409 too_late, 403 not_yours. #{SCREEN} #{LENS}",
            "parameters" => [ ID ]
          } },
          "/mail/deliveries/{id}/retry" => { "post" => {
            "summary" => "Send now an email that was held, failed, or waits for its hour, whatever was written since. Returns {delivery}. 409 too_late. #{SCREEN} #{LENS}", "parameters" => [ ID ]
          } },
          "/mail/messages/{id}" => { "get" => { "summary" => "One email with its body: {message #{MESSAGE}}. #{LENS}", "parameters" => [ ID ] } },
          "/mail/messages/{id}/files" => { "post" => {
            "summary" => "Copy the files of an email, to join the one that forwards it: {files [{filename, byte_size, picture_url (null unless the text can show it), signed_id}]}. 404 attachment_gone, 502 gmail_unavailable. #{SCREEN} #{LENS}", "parameters" => [ ID ]
          } },
          "/mail/invitations/{id}/answer" => { "post" => {
            "summary" => "Answer a meeting one of the mailboxes is invited to; an email leaves to its organizer at once, and answering again replaces it. Body: {answer (accepted, tentative, declined)}. " \
                         "Returns {invitation #{INVITATION}}. 409 not_answerable (cancelled, over, or without an organizer), 422 invalid_answer, 502 not_sent or access_lost. #{SCREEN} #{LENS}",
            "parameters" => [ ID ]
          } },
          "/mail/attachments/{id}" => { "get" => {
            "summary" => "The file, fetched from Gmail; `download=1` to save it. 404 attachment_gone, 502 gmail_unavailable. #{LENS}", "parameters" => [ ID, query("download", "1") ]
          } }
        }
      end

      def self.settings
        {
          "/my/hub/settings/mailboxes" => { "get" => {
            "summary" => "The shared mailboxes of the Mail space, for the settings screen: hub_mailboxes {hub, navigation, available (Google is set up on " \
                         "the server), colors, mailboxes [#{MAILBOX}], people [{id, name}] (who opens the Mail lens)}. #{ADMIN}"
          } },
          "/hub_settings/mailboxes/authorization" => { "post" => {
            "summary" => "Start connecting a mailbox: {url}, the address of Google's sign-in, where the screen goes. Body: {mailbox_id} to reconnect one. " \
                         "Google then sends the admin back to /mailboxes/callback. 422 google_not_configured. #{SCREEN} #{ADMIN}"
          } },
          "/hub_settings/mailboxes/{id}" => {
            "patch" => { "summary" => "Rename a mailbox or change its colour. Body: {name, color}. Returns {mailbox}. #{SCREEN} #{ADMIN}", "parameters" => [ ID ] },
            "delete" => { "summary" => "Erase a mailbox and the emails copied here; nothing changes in Gmail. 422 still_connected: disconnect it first. " \
                                       "#{SCREEN} #{ADMIN}", "parameters" => [ ID ] }
          },
          "/hub_settings/mailboxes/{id}/confirm" => { "post" => {
            "summary" => "Confirm the address Google recognised: the whole history starts to be copied. Body: {name, color}. Returns {mailbox}. " \
                         "422 already_confirmed. #{SCREEN} #{ADMIN}", "parameters" => [ ID ]
          } },
          "/hub_settings/mailboxes/{id}/disconnect" => { "post" => {
            "summary" => "Stop following a mailbox and forget its access; the emails already copied stay readable. Returns {mailbox}. " \
                         "422 not_connected. #{SCREEN} #{ADMIN}", "parameters" => [ ID ]
          } }
        }
      end
    end
  end
end
