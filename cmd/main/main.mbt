///|
/// Who runs a command: the agent.
let by_the_agent : String = "Run by the agent"

///|
/// The binary's commands, each answering its help.
enum Command {
  Doctor
  Ingest
  Feedback
  Handle
  Serve
  Changes
  Db
  Help
}

///|
impl @help.Command for Command with fn help(self) {
  match self {
    Feedback =>
      @help.CommandHelp::new(
        "feedback",
        group=by_the_agent,
        text="Read local versions with favourite and approval state, annotations and responses. Empty response means unhandled. Use the annotation id for handle.",
      )
    Handle =>
      @help.CommandHelp::new(
        "handle",
        group=by_the_agent,
        text="Record a response to a local annotation. Repeating the response leaves the review unchanged.",
        args=[
          @help.Arg::positional("id", help="Annotation ID from feedback."),
          @help.Arg::positional(
            "response",
            help="Response to display in the browser.",
          ),
          dry_flag(),
        ],
      )
    Serve =>
      @help.CommandHelp::new(
        "serve",
        group=by_the_agent,
        text="Serve the local library on IPv4 loopback until stopped. Open the returned URL.",
        args=[
          @help.Arg::option(
            "port",
            default="47127",
            help="Local port, or 0 for a free port.",
          ),
        ],
      )
    Changes =>
      @help.CommandHelp::new(
        "changes",
        group=by_the_agent,
        text="Read local changes since a cursor.",
        args=[@help.Arg::option("since", help="Cursor from a previous read.")],
      )
    Db =>
      @help.CommandHelp::new(
        "db",
        group=by_the_agent,
        text="Export the local store as JSON.",
        args=[
          @help.Arg::positional("verb", help="Use export.", values=[
            ("export", "Dump all tables."),
          ]),
        ],
      )
    Ingest =>
      @help.CommandHelp::new(
        "ingest",
        group=by_the_agent,
        text="Save a local batch. Run `moonlight ingest Atlas --shot Map=map.png --shot List=list.png`. Matching current versions are reused. The receipt lists version IDs, revisions and digests. New history is permanent.",
        args=[
          @help.Arg::positional("project", help="Project name."),
          @help.Arg::option(
            "shot",
            repeatable=true,
            value_name="SCREEN=PNG",
            help="One named local PNG. Repeat for each screen.",
          ),
          dry_flag(),
        ],
      )
    Doctor =>
      @help.CommandHelp::new(
        "doctor",
        group=by_the_agent,
        text=(
          #|Says whether this machine can run `moonlight`: reads everything, changes nothing.
          #|
          #|Answers `{"findings": [{"finding": "…", "fix": "…"}]}`, empty when there is nothing to fix.
        ),
      )
    Help =>
      @help.CommandHelp::new(
        "help",
        group=by_the_agent,
        text="Shows one topic of this manual, or all of it.",
        args=[
          @help.Arg::positional(
            "topic",
            help="The topic, or `all` for the whole manual; none answers the index.",
            required=false,
          ),
        ],
      )
  }
}

///|
/// The binary's manual, assembled from the help written on each type.
fn manual() -> @help.Help[Command] {
  @help.Help::new(
    @core.binary,
    text=(
      #|Moonlight is a local screenshot review tool for developers and their agents.
      #|
      #|Every command answers one JSON object on stdout. A refusal is `{"error": "…", "faults": [{"code": "…", "message": "…", "fix": "…"}]}`, its exit code the first fault's; each code is one of:
      #|
      #|{table:refusal}
      #|
      #|Run `moonlight doctor` first on a new host.
    ),
    args=[
      @help.Arg::option(
        "db",
        env="MOONLIGHT_DB",
        help="SQLite file, defaults to moonlight/moonlight.db under XDG_DATA_HOME or ~/.local/share.",
      ),
    ],
    commands=[Feedback, Handle, Serve, Ingest, Doctor, Changes, Db, Help],
  ).table("refusal", @core.Refusal::all())
}

///|
/// Prints `answer` and exits with its code.
fn finish(answer : @core.Answer) -> Unit {
  @output.answer(ToJson::to_json(answer))
  let code = answer.exit_code().get()
  if code != 0 {
    @env.exit(code)
  }
}

///|
/// Answers `help`: the index with no topic, else the topic, `all` the whole
/// manual.
fn help(manual : @help.Help[Command], args : @argparse.Matches) -> Unit {
  let answer = try {
    match args.values.get("topic") {
      Some([topic, ..]) if topic != "" => manual.topic_help(topic)
      _ => manual.index()
    }
  } catch {
    Faults(faults) => return finish(@core.Answer::usage(faults.join("; ")))
  }
  @output.markdown(answer)
}

///|
/// Entry point: parse argv into a `Request`, carry it to `handle`, print its
/// `Answer` with the exit code it derives.
fn dry_flag() -> @help.Arg {
  @help.Arg::flag("dry-run", help="Preview the change and roll it back.")
}

///|
fn value(args : @argparse.Matches, key : String) -> String {
  args.values.get(key).unwrap_or([]).last().unwrap_or("")
}

///|
async fn main {
  let argv = @env.args()[1:].to_owned()
  if argv == ["--version"] {
    @output.markdown("\{@core.binary} \{version}")
    return
  }
  let manual = manual()
  match manual.parse(argv, env=@env.get_env_vars()) {
    Answer(text) => @output.markdown(text)
    Refused(why) => finish(@core.Answer::usage(why))
    Run(command, args) => {
      let db = @db.path(
        value(args, "db"),
        name=@core.binary,
        env=@env.get_env_vars(),
      )
      let request : @core.Request = match command {
        Ingest =>
          Ingest(
            project=value(args, "project"),
            shots=FixedArray::from_array(args.values.get("shot").unwrap_or([])),
            dry_run=args.flags.get("dry-run").unwrap_or(false),
          )
        Feedback => Feedback
        Handle =>
          Handle(
            id=value(args, "id"),
            response=value(args, "response"),
            dry_run=args.flags.get("dry-run").unwrap_or(false),
          )
        Serve => return serve(db, value(args, "port"))
        Doctor => Doctor
        Changes => Changes(since=args.values.get("since").bind(a => a.last()))
        Db => Db(Export)
        Help => return help(manual, args)
      }
      finish(@service.handle(request, db~))
    }
  }
}
