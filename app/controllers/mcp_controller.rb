# frozen_string_literal: true

# How Claude, ChatGPT, Codex and Antigravity ask what you got done, and put
# something on a list: a Model Context Protocol server with two tools.
#
# One address speaking JSON-RPC, answered in plain JSON. No streams and no
# server-side session — every call is one question and one answer, which is
# all the protocol asks of a server that only has tools. That is four methods,
# so it is written out here rather than taken from a gem.
#
# There is no browser session either. The caller proves who it is with an
# access token from Oauth::TokensController, sent as a bearer token. A caller
# without one is told where to send the person to sign in, which is how these
# apps find the consent page by themselves from nothing but this address.
class McpController < ActionController::API
  include ActionController::HttpAuthentication::Token::ControllerMethods

  # Newest first. A client that asks for one of these gets it; any other gets
  # the newest, and decides for itself whether it can carry on.
  VERSIONS = %w[2025-11-25 2025-06-18 2025-03-26].freeze

  WHAT_I_DID = {
    name: "what_i_did",
    title: "What I did",
    description: "Lists the tasks the signed-in person finished (ticked off) in Done on one day, or over a run of days: " \
                 "grouped by team and day, each with its time, project, link and notes. Use it whenever they ask what " \
                 "they did, finished, shipped or worked on — for a standup, a timesheet, a weekly summary. Days are " \
                 "read in each team's own time zone, so prefer \"today\" and \"yesterday\" to working the date out.",
    inputSchema: {
      type: "object",
      properties: {
        date: { type: "string", description: "The day: YYYY-MM-DD, \"today\" or \"yesterday\". Today when left out." },
        end_date: { type: "string", description: "The last day of a run of days, in the same forms. At most #{WorkLog::MAX_DAYS} days." }
      },
      additionalProperties: false
    },
    annotations: { readOnlyHint: true, openWorldHint: false }
  }.freeze

  # The one way in for an assistant that runs no hook: claude.ai, a Claude
  # cloud session, ChatGPT. See Tasks::AddFromChat.
  ADD_TASK = {
    name: "add_task",
    title: "Add a task",
    description: "Puts a task on the signed-in person's list in Done, or on a colleague's. Use it when they ask to add " \
                 "something to their list, to be reminded to do something, or to assign work to somebody. Write the " \
                 "title as the thing to do, short and plain, and put any detail in the notes. If a name is not found, " \
                 "the answer lists the names there are: pick one or ask the person, never guess.",
    inputSchema: {
      type: "object",
      properties: {
        title: { type: "string", description: "What to do, in a short line." },
        notes: { type: "string", description: "Anything that helps somebody pick it up: context, steps, what was decided." },
        url: { type: "string", description: "A web link (https) the task is about." },
        assignee: { type: "string", description: "A colleague's name or email, to put it on their list. Left out, it goes on the person's own." },
        project: { type: "string", description: "The name of a project to file it under." },
        team: { type: "string", description: "The team's name. Only for somebody on more than one team; left out, it goes to the one they last had open." }
      },
      required: %w[title],
      additionalProperties: false
    },
    annotations: { readOnlyHint: false, destructiveHint: false, idempotentHint: false, openWorldHint: false }
  }.freeze

  TOOLS = [ WHAT_I_DID, ADD_TASK ].freeze
  ADD_TASK_ARGUMENTS = ADD_TASK.dig(:inputSchema, :properties).keys.freeze

  METHOD_NOT_FOUND = { error: { code: -32_601, message: "Method not found." } }.freeze
  UNKNOWN_TOOL = { error: { code: -32_602, message: "Unknown tool." } }.freeze

  rate_limit to: 120, within: 1.minute, by: -> { request.remote_ip }

  before_action :set_grant

  # A GET would open a stream for the server to speak first. It never does.
  def show = head :method_not_allowed

  def create
    message = JSON.parse(request.raw_post)
    return render_invalid(-32_600, "Invalid request.") unless message.is_a?(Hash)
    # A notification, or an answer to something we never asked: nothing to say.
    return head :accepted unless message.key?("id") && message["method"].is_a?(String)

    render json: { jsonrpc: "2.0", id: message["id"], **answer(message["method"], message["params"]) }
  rescue JSON::ParserError
    render_invalid(-32_700, "Parse error.")
  end

  private

  # The one lookup here that does not start from a team: the token says who
  # this is, and WorkLog and Tasks::AddFromChat go through their teams from
  # there.
  def set_grant
    @grant = authenticate_with_http_token { |token, _| OauthGrant.with_access_token(token) }
    return if @grant

    response.headers["WWW-Authenticate"] = %(Bearer resource_metadata="#{oauth_protected_resource_url}")
    head :unauthorized
  end

  def answer(name, arguments)
    arguments = {} unless arguments.is_a?(Hash)

    case name
    when "initialize" then { result: handshake(arguments["protocolVersion"]) }
    when "ping" then { result: {} }
    when "tools/list" then { result: { tools: TOOLS } }
    when "tools/call" then call_tool(arguments)
    else METHOD_NOT_FOUND
    end
  end

  def handshake(version)
    {
      protocolVersion: VERSIONS.include?(version) ? version : VERSIONS.first,
      capabilities: { tools: {} },
      serverInfo: { name: "done", title: Rails.configuration.x.app_name, version: "1.0.0" },
      instructions: "Answers what the signed-in person got done on a given day, from the tasks they ticked off, " \
                    "and adds tasks to their list or a colleague's."
    }
  end

  # A date we could not read, or a name that picks out nobody, is the tool's
  # own answer, flagged as a failure — the assistant can read it and try
  # again — not a protocol error.
  def call_tool(call)
    arguments = call["arguments"].is_a?(Hash) ? call["arguments"] : {}

    case call["name"]
    when WHAT_I_DID[:name] then what_i_did(arguments)
    when ADD_TASK[:name] then add_task(arguments)
    else UNKNOWN_TOOL
    end
  end

  def what_i_did(arguments)
    { result: said(WorkLog.new(user: @grant.user, from: arguments["date"], to: arguments["end_date"]).to_s) }
  rescue WorkLog::Invalid => error
    { result: said(error.message, failed: true) }
  end

  def add_task(arguments)
    given = arguments.slice(*ADD_TASK_ARGUMENTS.map(&:to_s)).transform_values(&:to_s).symbolize_keys
    result = Tasks::AddFromChat.call(user: @grant.user, source: @grant.oauth_client.source, **given)
    return { result: said(result.error, failed: true) } if result.failure?

    { result: said(added(result.value)) }
  end

  # What the assistant tells the person: whose list, which team, which project.
  def added(task)
    whose = task.assignee == @grant.user ? "your list" : "#{task.owner_name}’s list"
    [
      "Added “#{task.title}” to #{whose} in #{task.team.name}#{" under #{task.project.name}" if task.project}.",
      ("They have not joined yet. It is theirs when they accept." if task.invitation)
    ].compact.join(" ")
  end

  def said(text, failed: false) = { content: [ { type: "text", text: text } ], isError: failed }

  def render_invalid(code, message)
    render json: { jsonrpc: "2.0", id: nil, error: { code: code, message: message } }, status: :bad_request
  end
end
