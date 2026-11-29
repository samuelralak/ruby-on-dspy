"""The docs inventory's hand-read facts about examples and pages, applied over the analysis's own rules.

Each entry was read by hand from the docs at DSPy 3.5.0. An example's entry replaces or extends what the rules found:
its summary, role, features, needs, continuations, additions and reasons, determinism, notes and model calls. A page's
entry holds a note, and facts for every example on it.

The home page's blocks are DSPy's docs code, copied under DSPy's MIT licence, whose notice is
python/conformance/LICENSE-DSPy.
"""

from typing import Final, NotRequired, TypedDict


class HomeBlock(TypedDict):
    """A block of the home page, whose code lives in its HTML template and hero script, not in Markdown."""

    page: str
    file: str
    line: int
    lang: str
    code: str


class Override(TypedDict, total=False):
    """What a reader found that the rules did not, for one example or for every example on a page."""

    summary: str
    role: str
    calls: str
    notes: list[str]
    cannot: list[str]
    nondeterministic: list[str]
    deterministic_ok: list[str]
    needs: dict[str, list[str]]
    add_features: list[str]
    drop_features: list[str]
    add_additions: list[str]
    drop_additions: list[str]
    defined_elsewhere: list[str]
    continues: dict[str, list[str]]
    self_contained: str
    coverage: str
    py_only_blocks: bool


class PageNote(TypedDict):
    """A page's note, and what holds for each example on it."""

    note: NotRequired[str]
    all: NotRequired[Override]


HTML: Final = "docs/overrides/home.html"
JS: Final = "docs/docs/js/hero-interactive.js"

# The home page's code lives in its HTML template and its hero script, not in Markdown.
HOME: Final[list[HomeBlock]] = [
    HomeBlock(
        page="/current/",
        file=HTML,
        line=94,
        lang="python",
        code='''lm = dspy.LM("openai/gpt-5.4-nano")

class ExtractEvent(dspy.Signature):
    """Extract event details from an email."""
    email: str = dspy.InputField()
    event_name: str = dspy.OutputField()
    date: str = dspy.OutputField()

extract = dspy.Predict(ExtractEvent)
extract(email=inbox_message)''',
    ),
    HomeBlock(
        page="/current/",
        file=JS,
        line=13,
        lang="python",
        code="""lm = dspy.LM("openai/gpt-5.4-nano")
lm = dspy.LM("anthropic/claude-sonnet-4-20250514")
lm = dspy.LM("openrouter/deepseek/deepseek-r1")
lm = dspy.LM("ollama_chat/llama3.2")""",
    ),
    HomeBlock(
        page="/current/",
        file=JS,
        line=20,
        lang="python",
        code='''class ExtractEvent(dspy.Signature):
    """Extract event details from an email."""
    email: str = dspy.InputField()
    event_name: str = dspy.OutputField()
    date: str = dspy.OutputField()
    location: str = dspy.OutputField()
    rsvp_required: bool = dspy.OutputField()
    attendees: list[str] = dspy.OutputField()
    urgency: Literal["low", "medium", "high"] = dspy.OutputField()
    duration_minutes: int = dspy.OutputField()
    is_virtual: bool = dspy.OutputField()
    calendar: Literal["work", "personal"] = dspy.OutputField()
    subject: str = dspy.InputField()''',
    ),
    HomeBlock(
        page="/current/",
        file=JS,
        line=71,
        lang="python",
        code='''def check_calendar(date: str) -> bool:
    """Check for scheduling conflicts."""
    return calendar.has_conflict(date)

extract = dspy.ReAct(ExtractEvent, tools=[check_calendar])
extract(email=inbox_message)''',
    ),
    HomeBlock(
        page="/current/",
        file=HTML,
        line=164,
        lang="python",
        code='''class Triage(dspy.Signature):
    """Route a support ticket."""
    ticket: str = dspy.InputField()
    urgency: Literal["low", "high"] = dspy.OutputField()
    team: str = dspy.OutputField()''',
    ),
    HomeBlock(
        page="/current/",
        file=HTML,
        line=184,
        lang="python",
        code="""# Direct completion
classify = dspy.Predict(Triage)

# Add step-by-step reasoning
classify = dspy.ChainOfThought(Triage)

# Add tools and a reasoning loop
classify = dspy.ReAct(Triage, tools=[search])""",
    ),
    HomeBlock(
        page="/current/",
        file=HTML,
        line=207,
        lang="python",
        code="""tp = dspy.GEPA(
    metric=semantic_f1,
    auto="medium")
opt = tp.compile(rag, trainset)

opt.save("rag.v2.json")""",
    ),
    HomeBlock(
        page="/current/",
        file=HTML,
        line=251,
        lang="python",
        code='''class Extract(dspy.Signature):
    """Extract contact info."""
    message: str = dspy.InputField()
    name: str = dspy.OutputField()
    email: Optional[str] = dspy.OutputField()
    intent: Literal[
        "meeting", "intro", "follow-up"
    ] = dspy.OutputField()

extract = dspy.Predict(Extract)
extract(message="I'm Sarah"
    "(sarah@acme.co). Meet Thursday?")''',
    ),
    HomeBlock(
        page="/current/",
        file=HTML,
        line=277,
        lang="python",
        code='''def search(query: str) -> list[str]:
    """Search a knowledge base."""
    return kb.query(query, k=3)

def calc(expr: str) -> float:
    """Evaluate a math expression."""
    return dspy.PythonInterpreter({}).execute(expr)

agent = dspy.ReAct(
    "question -> answer",
    tools=[search, calc])
agent(question="GDP per capita of France?")''',
    ),
    HomeBlock(
        page="/current/",
        file=HTML,
        line=303,
        lang="python",
        code="""class FactCheck(dspy.Module):
    def __init__(self):
        self.find = dspy.ChainOfThought(
            "article -> claims: list[str]")
        self.verify = dspy.ChainOfThought(
            "claim, source -> verdict")

    def forward(self, article):
        found = self.find(article=article)
        return [
            self.verify(claim=c, source=article)
            for c in found.claims]""",
    ),
    HomeBlock(
        page="/current/",
        file=HTML,
        line=328,
        lang="python",
        code='''class AnalyzeChart(dspy.Signature):
    """Describe the trend and key data points in a chart."""
    chart: dspy.Image = dspy.InputField()
    title: str = dspy.OutputField()
    trend: str = dspy.OutputField()
    data_points: list[dict] = dspy.OutputField()

analyze = dspy.Predict(AnalyzeChart)
analyze(chart=dspy.Image("quarterly_revenue.png"))''',
    ),
    HomeBlock(
        page="/current/",
        file=HTML,
        line=351,
        lang="python",
        code="""optimizer = dspy.GEPA(
    metric=accuracy, auto="medium")
optimized = optimizer.compile(
    extract, trainset=labeled_emails)

optimized.save("extract_v2.json")""",
    ),
]


PAGE_NOTES: Final[dict[str, PageNote]] = {
    "/current/": {
        "note": (
            "Home page: code lives in docs/overrides/home.html and docs/docs/js/hero-interactive.js. Fragments: "
            "inbox_message, kb, calendar, semantic_f1, rag, trainset, accuracy, labeled_emails are never "
            "defined."
        ),
    },
    "/current/getting-started/metrics/": {
        "all": {"needs": {"datasets": ["haiku_examples.jsonl (gist b64412e6, 800 rows)"]}},
    },
    "/current/tutorials/rag/": {
        "note": (
            "RAG over the RAG-QA Arena Tech corpus (28,436 docs) with OpenAI embeddings and FAISS; the page "
            "reports MIPROv2 medium at about $1.5 and 20-30 minutes."
        ),
    },
    "/current/tutorials/agents/": {
        "note": (
            "ReAct over the public ColBERTv2 wiki17 server; the page reports about $5 of GPT-4o calls and ~30 "
            "minutes to optimize a Llama-3.2-3B ReAct agent."
        ),
    },
    "/current/tutorials/multihop_search/": {
        "note": (
            "BM25 (bm25s) over 5.2M Wikipedia abstracts held in memory; the page reports about $5 of GPT-4o "
            "calls and ~35 minutes."
        ),
    },
    "/current/tutorials/classification_finetuning/": {
        "note": (
            "Finetunes Llama-3.2-1B locally (LocalProvider, SGLang, torch, trl, peft) on a GPU, with "
            "gpt-4o-mini as teacher."
        ),
    },
    "/current/tutorials/games/": {
        "note": (
            "AlfWorld/TextWorld simulator; the DSPy 3.5.0 wheel omits dspy/datasets/alfworld/base_config.yml, "
            "which alfworld.py:26-29 opens, so AlfWorld() fails on the released wheel even in Python."
        ),
    },
    "/current/tutorials/rl_papillon/": {
        "note": "Arbor GRPO on Qwen2.5-1.5B; the page trains on 4 GPUs and installs DSPy from git main.",
    },
    "/current/tutorials/rl_multihop/": {
        "note": "Arbor GRPO on Qwen2.5-1.5B over the 5.2M-abstract BM25 index; 4 GPUs per the page.",
    },
    "/current/tutorials/gepa_trusted_monitor/": {
        "note": (
            "ControlArena/Inspect AI evaluation pipeline around a DSPy monitor; only the monitor's signature, "
            "program and GEPA run are DSPy."
        ),
    },
    "/current/tutorials/dataframe_rlm/cohort_analysis/cohort_analysis_demo/": {
        "all": {"cannot": ["the notebook hands pandas DataFrames to RLM's Python sandbox (SandboxSerializable)"]},
        "note": (
            "Live but not in the nav; RLM over generated parquet files (generate_cohort_data.py, dataframe.py "
            "beside the notebook)."
        ),
    },
    "/current/api/primitives/Example/": {"all": {"add_additions": ["Example primitive"]}},
    "/current/deep-dive/data-handling/examples/": {
        "all": {"add_additions": ["Example primitive"]},
        "note": "Live but not in the nav (deep-dive pages predate Getting Started).",
    },
    "/current/deep-dive/data-handling/built-in-datasets/": {
        "all": {"add_additions": ["dspy.datasets loaders and dspy.utils.download"]},
    },
    "/current/deep-dive/data-handling/loading-custom-data/": {
        "all": {"add_additions": ["dspy.datasets loaders and dspy.utils.download"]},
    },
    "/current/api/signatures/Signature/": {"all": {"add_additions": ["Signature editing API"]}},
    "linked:papillon": {
        "all": {"notes": ["written for dspy-ai 2.5.41 (the notebook pins it)"]},
        "note": (
            "The page tutorials/papillon is one line linking Columbia-NLP-Lab/PAPILLON's notebook (HEAD "
            "594e7ebe5ab8), which pins dspy-ai==2.5.41 and serves Llama-3.1-8B through SGLang on a GPU."
        ),
    },
}

OVERRIDES: Final[dict[str, Override]] = {
    # ---- home
    "index#0": {
        "summary": "Hero: declares ExtractEvent (email -> event_name, date) and calls Predict on an inbox message",
        "defined_elsewhere": [],
    },
    "index#1": {
        "summary": (
            "Hero variant 'Change LLM': the same program on OpenAI, Anthropic, OpenRouter and a local Ollama model"
        ),
        "notes": ["ollama_chat/llama3.2 needs Ollama on localhost"],
    },
    "index#2": {
        "summary": "Hero variant 'Add a Field': one more output (str, bool, list[str], Literal, int) or input field",
    },
    "index#3": {"summary": "Hero variant 'Make it an Agent': ExtractEvent as a ReAct with a check_calendar tool"},
    "index#4": {"summary": "Feature card: a Triage signature with a Literal urgency"},
    "index#5": {"summary": "Feature card: the same signature under Predict, ChainOfThought and ReAct"},
    "index#6": {"summary": "Feature card: GEPA compile of a RAG program, then save to rag.v2.json"},
    "index#7": {"summary": "Tab 'Extract': contact extraction with Optional and Literal outputs"},
    "index#8": {
        "summary": "Tab 'Agent': ReAct with a search tool and a calculator tool built on dspy.PythonInterpreter",
        "cannot": ["the calc tool runs DSPy's PythonInterpreter (Deno sandbox)"],
    },
    "index#9": {
        "summary": "Tab 'Modules': FactCheck finds claims, then verifies each with a second ChainOfThought",
        "notes": [
            (
                "forward returns a list of Predictions; DSPyRb::Module#forward must return a Prediction, so the "
                "Ruby form wraps the list"
            ),
            "no super().__init__() (fine in Python 3.5.0)",
        ],
    },
    "index#10": {
        "summary": "Tab 'Multimodal': an Image input with list[dict] output",
        "needs": {"files": ["quarterly_revenue.png"]},
    },
    "index#11": {"summary": "Tab 'Optimize': GEPA compile of the extractor, then save"},
    # ---- getting started
    "getting-started/installation#1": {
        "summary": "Calls the LM directly with a prompt string and prints the list it returns",
        "calls": "1",
    },
    "getting-started/first-program#0": {"calls": "1"},
    "getting-started/react-and-tools#4": {"summary": "Prints each message of the ReAct result's history"},
    "getting-started/composing-modules#1": {
        "summary": "Runs HaikuEnsemble(n=5) once",
        "calls": "ReAct writer (up to 6 calls with max_iters=5) + 1 judge call",
    },
    "getting-started/metrics#2": {"calls": "~100 val rows x the ReAct haiku bot (2 to 21 calls each)"},
    "getting-started/gepa-optimization#1": {
        "cannot": [
            "the metric is haiku_metric.py from a gist: 20 checks on spaCy en_core_web_md and pyphen, Python only",
        ],
        "needs": {
            "python_packages": ["spacy", "pyphen", "en_core_web_md"],
            "datasets": ["haiku_metric.py (gist 228848f9)"],
        },
    },
    "getting-started/gepa-optimization#2": {
        "calls": (
            "GEPA auto=light on ReAct (one predictor) with 100 val rows: 780 metric calls by DSPy's formula "
            "(gepa.py:510-540, which reproduces the 560 and 1,643 the GEPA tutorials log), each a ReAct run of "
            "2 to 21 calls plus Wikipedia lookups, plus ~10 reflection calls to gpt-5.4: a few thousand calls"
        ),
    },
    # ---- diving deeper
    "diving-deeper/react#1": Override(
        role="illustrative",
        summary="Shape of one ReAct history turn: next_thought plus native tool calls",
    ),
    "diving-deeper/react#3": {"summary": "Runs the agent under Anthropic with an lm15 CacheConfig prompt-cache prefix"},
    "diving-deeper/tools#2": {"summary": "Wraps search as a dspy.Tool with its own name and description"},
    "diving-deeper/tools#3": {
        "summary": "Calls an async tool from sync code under allow_tool_async_sync_conversion",
        "add_additions": ["Async API"],
    },
    "diving-deeper/tools#5": {"summary": "Builds ToolCalls from a list of dicts"},
    "diving-deeper/tools#6": {"summary": "Converts an MCP session's tool into a dspy.Tool"},
    # ---- tutorials: build
    "tutorials/conversation_history#0": {
        "summary": "Chat loop: reads questions from stdin, passes a growing dspy.History, then prints inspect_history",
        "calls": "1 per typed question",
    },
    "tutorials/conversation_history#1": {
        "summary": "Adds a demo whose input holds a History, calls once, prints inspect_history",
        "calls": "1",
    },
    "tutorials/customer_service_agent#6": {"summary": "In-memory user and flight databases of pydantic objects"},
    "tutorials/customer_service_agent#7": {
        "summary": "Defines seven airline tools over the databases (random confirmation ids)",
    },
    "tutorials/customer_service_agent#11": {
        "summary": "Asks the agent to book a flight and prints the trajectory",
        "calls": "ReAct: 2 to 21 calls",
    },
    "tutorials/customer_service_agent#12": {"summary": "Prints the itinerary database the tools wrote"},
    "tutorials/customer_service_agent#14": {
        "summary": "Asks the agent to change the booking (needs the confirmation number pasted in)",
        "calls": "ReAct: 2 to 21 calls",
        "nondeterministic": ["needs a confirmation number copied from the previous run"],
    },
    "tutorials/custom_module#5": Override(
        role="illustrative",
        summary="Template of a dspy.Module with placeholder constructor and forward",
    ),
    "tutorials/custom_module#6": {
        "summary": "RAG module: Predict writes a query, ColBERTv2 retrieves, ChainOfThought answers",
        "notes": ["forward returns a string (.answer), not a Prediction"],
    },
    "tutorials/rag#9": {"summary": "Shows one raw datapoint"},
    "tutorials/rag#11": {"summary": "Shuffles with Random(0) and splits 200/300/500"},
    "tutorials/rag#12": {
        "summary": "Scores one ChainOfThought answer with SemanticF1(decompositional=True)",
        "calls": "2 (program + judge)",
    },
    "tutorials/rag#14": {"calls": "300 devset rows x (1 CoT + 1 SemanticF1 call) = ~600"},
    "tutorials/rag#18": {
        "summary": "Loads 28,436 documents and builds an Embeddings index with OpenAI text-embedding-3-small (FAISS)",
        "needs": {"python_packages": ["faiss-cpu", "numpy"]},
        "calls": "embedding calls for 28,436 documents (batched)",
    },
    "tutorials/rag#22": {"calls": "300 x (1 query embedding + 1 CoT + 1 SemanticF1) = ~900"},
    "tutorials/rag#23": {
        "calls": (
            "MIPROv2 auto=medium, 1 predictor, demos 2/2: thousands of program and judge calls; the page "
            "reports ~$1.5 and 20-30 minutes"
        ),
    },
    "tutorials/rag#26": {"calls": "~900, as rag#22"},
    "tutorials/rag#27": {"summary": "Sums the cost of every call in the LM's history"},
    "tutorials/agents#4": {
        "needs": {"services": ["a host serving Llama-3.2-3B-Instruct (provider left as <provider>)"]},
    },
    "tutorials/agents#12": {
        "summary": "Wraps the agent so a failure scores as no titles, then evaluates it",
        "calls": "100 dev claims x ReAct (2 to 21 calls) + ColBERT lookups; the page shows 5m22s",
    },
    "tutorials/agents#14": {
        "calls": "MIPROv2 auto=medium with GPT-4o as prompt model and teacher: the page reports ~$5 and ~30 minutes",
    },
    "tutorials/entity_extraction#9": {"calls": "200 x 1 CoT call"},
    "tutorials/entity_extraction#11": {
        "calls": "MIPROv2 auto=medium, minibatch=False, 4 bootstrapped demos: hundreds to low thousands of calls",
    },
    "tutorials/entity_extraction#14": {"summary": "Sums the cost of every call in the LM's history"},
    "tutorials/jev_decisions#3": {
        "summary": "Calls the triage predictor and prints each decision's value, probability and level",
        "notes": ["Noul/Score/Choice values carry probabilities, which need logprobs or the Jev model"],
    },
    "tutorials/jev_decisions#4": {"summary": "Sets per-field decision thresholds, cuts and weights on the predictor"},
    "tutorials/jev_decisions#7": {
        "summary": "Switches the predictor to Jev (typesafe:jev-latest)",
        "needs": {"keys": ["TYPESAFE_API_KEY"]},
    },
    "tutorials/jev_decisions#9": {"summary": "Sets the criteria the urgent decision is judged by"},
    "tutorials/multihop_search#6": {"summary": "Downloads and untars 5.2M Wikipedia abstracts (2017)", "role": "setup"},
    "tutorials/multihop_search#7": {"summary": "Reads the abstracts into a corpus list (5,233,330 strings)"},
    "tutorials/multihop_search#8": {"summary": "Builds a bm25s index over the corpus"},
    "tutorials/multihop_search#14": {"calls": "300 dev claims x 4 hops x 2 CoT calls = ~2,400"},
    "tutorials/multihop_search#16": {"calls": "MIPROv2 auto=medium with GPT-4o: the page reports ~$5 and ~35 minutes"},
    "tutorials/image_generation_prompting#4": {
        "summary": "Generates an image with fal.ai Flux and wraps its URL in dspy.Image; displays with PIL",
    },
    "tutorials/image_generation_prompting#5": {
        "summary": "Up to 5 rounds: generate an image, have Predict judge it against the prompt, revise",
        "calls": "up to 5 image generations + 5 vision LM calls",
    },
    "tutorials/audio#7": {
        "calls": (
            "BootstrapRS over 50 train rows, candidate programs evaluated on the trainset: hundreds of "
            "audio-model calls"
        ),
    },
    "tutorials/audio#10": {"summary": "TTS through the OpenAI SDK, cached on disk as WAV, returned as dspy.Audio"},
    "tutorials/audio#12": {"summary": "Audio similarity metric from wav2vec2 embeddings, then Evaluate"},
    "tutorials/audio#14": {"summary": "Plays the generated audio in the notebook"},
    "tutorials/audio#17": {"summary": "Plays the optimized program's audio"},
    # ---- tutorials: optimize
    "tutorials/math#6": {
        "needs": {
            "python_packages": ["math_equivalence (pip install git+https://github.com/hendrycks/math.git)", "datasets"],
        },
    },
    "tutorials/math#9": {"calls": "350 dev problems x 1 CoT call; the page shows 1m30s"},
    "tutorials/math#11": {"calls": "MIPROv2 auto=medium with GPT-4o teacher: thousands of calls"},
    "tutorials/classification_finetuning#7": {"summary": "Shows the 77 Banking77 class names"},
    "tutorials/classification_finetuning#14": {"summary": "Launches the finetuned local model"},
    "tutorials/classification_finetuning#16": {"summary": "Takes 100 labelled rows as the devset"},
    "tutorials/classification_finetuning#20": {"summary": "Stops the local model server"},
    "tutorials/classification_finetuning#22": {"summary": "Launches the second finetuned model"},
    "tutorials/tool_use#5": {"summary": "Downloads ToolHop.json and shuffles it"},
    "tutorials/tool_use#6": {
        "summary": "Turns each datapoint's Python function source into callables with exec, then into Examples",
        "cannot": ["the tools are Python functions exec'd from ToolHop's own source code"],
    },
    "tutorials/tool_use#10": {"calls": "SIMBA max_steps=12 over 100 train rows: thousands of calls"},
    "tutorials/games#6": {"cannot": ["the agent acts in the AlfWorld/TextWorld simulator, a Python environment pool"]},
    "tutorials/games#16": {"calls": "MIPROv2 auto=light, each trial episode up to 50 steps: thousands of calls"},
    "tutorials/gepa_aime#4": {
        "notes": ["reads the key with input() and passes api_key:; dspy-rb takes it through DSPyRb.config.env"],
    },
    "tutorials/gepa_aime#6": {"summary": "Builds 45 train, 45 val and 150 test problems"},
    "tutorials/gepa_aime#10": {"calls": "150 test problems x 1 CoT call"},
    "tutorials/gepa_aime#12": {
        "calls": (
            "GEPA auto=light: the page logs ~560 metric calls (6.22 full evals), each 1 CoT call, plus "
            "reflection calls to gpt-5 with 32k tokens"
        ),
    },
    "tutorials/gepa_facilitysupportanalyzer#6": {"summary": "Builds 66/66/68 splits of the facility-support dataset"},
    "tutorials/gepa_facilitysupportanalyzer#13": {
        "calls": "the page logs ~1,643 metric calls, each 3 CoT calls, plus gpt-5 reflection calls",
    },
    "tutorials/gepa_facilitysupportanalyzer#16": {
        "summary": "Draws GEPA's candidate tree as Graphviz from detailed_results",
    },
    "tutorials/gepa_papillon#11": {
        "calls": (
            "the page logs ~450 metric calls, each PAPILLON (3 calls) + LLMJudge (2 calls), plus gpt-4.1 reflection"
        ),
    },
    "tutorials/gepa_trusted_monitor#3": {"summary": "Loads 6,369 APPS backdoor samples through ControlArena"},
    "tutorials/gepa_trusted_monitor#10": {"summary": "Shows the feedback metric on three score pairs"},
    "tutorials/gepa_trusted_monitor#11": {
        "calls": "the page logs ~600 metric calls, each 2 monitor calls, plus gpt-5 reflection",
    },
    "tutorials/gepa_trusted_monitor#14": {
        "summary": "Sets the log folder, epochs and sample limit for the Inspect eval",
    },
    "tutorials/gepa_trusted_monitor#19": {"summary": "Loads or builds the samples dataframe from Inspect logs"},
    "tutorials/gepa_trusted_monitor#20": {"summary": "Collects suspicion scores into a dataframe"},
    "tutorials/gepa_trusted_monitor#21": {"summary": "Plots suspicion score histograms with plotly"},
    "tutorials/gepa_trusted_monitor#22": {"summary": "Computes safety at each audit budget"},
    "tutorials/gepa_trusted_monitor#23": {"summary": "Plots safety against audit budget"},
    "tutorials/rl_multihop#5": {"summary": "Loads the abstracts and builds the bm25s index"},
    # ---- tools, dev, deploy
    "tutorials/mcp#1": {
        "summary": "A whole FastMCP airline server: pydantic models, databases and seven @mcp.tool functions",
        "cannot": ["the MCP server is a Python program (FastMCP); a Ruby MCP server could stand in"],
    },
    "tutorials/mcp#2": {"summary": "Excerpt: creates the MCP server object", "cannot": ["Python MCP server code"]},
    "tutorials/mcp#3": {"summary": "Excerpt: the Flight model", "cannot": ["Python MCP server code"]},
    "tutorials/mcp#4": {"summary": "Excerpt: the user database", "cannot": ["Python MCP server code"]},
    "tutorials/mcp#5": {"summary": "Excerpt: one @mcp.tool function", "cannot": ["Python MCP server code"]},
    "tutorials/mcp#6": {"summary": "Excerpt: runs the server", "cannot": ["Python MCP server code"]},
    "tutorials/mcp#7": {"summary": "Connects to the server over stdio, lists its tools and converts them to dspy.Tool"},
    "tutorials/mcp#10": {
        "summary": "Full client: MCP tools into a ReAct agent, called with acall",
        "calls": "ReAct: 2 to 21 calls",
    },
    "tutorials/custom_lm_engines#1": {"summary": "PiEngine: an lm15 engine that shells out to the pi CLI"},
    "tutorials/output_refinement/best-of-n-and-refine#4": {
        "notes": [
            (
                "calls factuality_judge(statement) positionally; DSPy 3.5.0 predictors refuse positional "
                "arguments (predict.py:140-148), so this example raises in Python too"
            ),
        ],
    },
    "tutorials/output_refinement/best-of-n-and-refine#5": {"calls": "up to 50 CoT calls (N=50)"},
    "tutorials/saving#0": {
        "needs": {"python_packages": ["datasets"]},
        "calls": "BootstrapFewShot over 10 GSM8K rows: about 10 to 20 calls",
    },
    "tutorials/cache#0": {
        "notes": ["the second call is a cache hit with empty usage; dspy-rb's Call carries cache_hit"],
    },
    "tutorials/cache#2": {
        "summary": "Calls the LM directly with and without a CacheConfig hint, and copies it without one",
    },
    "tutorials/cache#9": {"summary": "Template of a custom Cache subclass"},
    "tutorials/cache#10": {"summary": "Installs the custom cache as dspy.cache"},
    "tutorials/cache#11": {"summary": "A Cache subclass that keys on messages only, installed as dspy.cache"},
    "tutorials/deployment#2": {
        "summary": "FastAPI app serving an asyncified ChainOfThought",
        "cannot": ["a Python FastAPI server; the Ruby counterpart is a Rails or Rack endpoint, a different program"],
    },
    "tutorials/deployment#3": {
        "summary": "Adds a streaming FastAPI endpoint with streamify and streaming_response",
        "cannot": ["a Python FastAPI server"],
    },
    "tutorials/deployment#5": {"summary": "Posts a question to the running FastAPI server and prints the JSON"},
    "tutorials/deployment#8": {
        "summary": "Logs a chat-style DSPy program as an MLflow model for serving",
        "cannot": ["MLflow's dspy flavour pickles a Python DSPy program"],
    },
    "tutorials/observability#6": {
        "notes": [
            (
                "prints agent.answer, which does not exist; the doc's own code raises AttributeError (should be "
                "prediction.answer)"
            ),
        ],
        "needs": {"keys": ["TAVILY_API_KEY"]},
    },
    "tutorials/observability#7": {
        "summary": "A BaseCallback that prints each module's outputs, set through configure(callbacks=)",
    },
    "tutorials/optimizer_tracking#3": {
        "needs": {"python_packages": ["datasets"]},
        "calls": "MIPROv2 auto=light over GSM8K's full train split with GPT-4o: thousands of calls",
    },
    "tutorials/streaming#6": {"summary": "A StatusMessageProvider with custom LM start and end messages"},
    "tutorials/async#3": {
        "notes": [
            (
                "passes the first Prediction as the next input; dspy-rb inputs must be JSON values, so the Ruby "
                "form passes .answer"
            ),
        ],
    },
    # ---- real world
    "tutorials/llms_txt_generation#3": {"calls": "4 CoT calls"},
    "tutorials/mem0_react_agent#4": {
        "calls": "7 conversations x ReAct (2 to 21 calls), plus mem0's own OpenAI LLM and embedding calls",
    },
    "tutorials/yahoo_finance_react#4": {"calls": "3 queries x ReAct (max_iters=6: up to 7 calls)"},
    "tutorials/email_extraction#8": {"calls": "3 emails x 4 CoT calls"},
    "tutorials/sample_code_generation#4": {"nondeterministic": ["reads stdin in the interactive mode"]},
    "tutorials/ai_text_game#4": {"nondeterministic": ["reads stdin (an interactive game)"]},
    # ---- API: adapters, evaluation, experimental
    "api/adapters/Adapter#doc0": Override(
        role="illustrative",
        summary="Shape of the Prompt that Adapter.format returns (system, demos, history, current input)",
    ),
    "api/adapters/TwoStepAdapter#doc0": {
        "notes": ['calls program("...") positionally, which DSPy 3.5.0 predictors refuse; it raises in Python too'],
    },
    "api/evaluation/answer_exact_match#doc0": {
        "summary": "answer_exact_match on an Example with two acceptable answers, at frac 1.0 and 0.5",
        "calls": "0",
    },
    "api/evaluation/answer_passage_match#doc0": {
        "summary": "answer_passage_match against a Prediction's context passages",
        "calls": "0",
    },
    "api/experimental/Citations#doc0": {
        "summary": "Anthropic citations: Documents in, Citations out, printed per citation",
        "needs": {"keys": ["ANTHROPIC_API_KEY"]},
    },
    "api/experimental/Citations#doc1": {"summary": "Builds Citations from a list of dicts", "calls": "0"},
    "api/experimental/DecisionTypes#3": {
        "summary": "Decision types whose criteria are dicts (what, examples, not_for)",
    },
    # ---- API: models
    "api/models/Embedder#0": {
        "summary": "Embeds two strings with OpenAI, and builds an Embedder for an OpenAI-compatible endpoint",
    },
    "api/models/Embedder#1": {"summary": "An Azure embedding deployment"},
    "api/models/Embedder#2": {
        "summary": "Embeddings over a Python function that calls Cohere through LiteLLM",
        "cannot": ["the embedder is a Python function (litellm.embedding)"],
    },
    "api/models/Embedder#doc0": {
        "summary": "Embeds two strings in batches and checks the array shape",
        "needs": {"python_packages": ["numpy"]},
    },
    "api/models/Embedder#doc1": {"summary": "A sentence-transformers model's encode as the embedder"},
    "api/models/Embedder#doc2": {
        "summary": "A NumPy random function as the embedder",
        "cannot": ["the embedder is a Python function"],
    },
    "api/models/LM#1": {"summary": "NovaText: an lm15 engine around LiteLLM's Bedrock client, with error mapping"},
    # ---- API: modules
    "api/modules/RLM#2": Override(
        role="illustrative",
        summary="Code the model writes inside RLM's sandbox: peek at the data",
    ),
    "api/modules/RLM#3": Override(role="illustrative", summary="Model-written sandbox code: regex search"),
    "api/modules/RLM#4": Override(role="illustrative", summary="Model-written sandbox code: llm_query sub-call"),
    "api/modules/RLM#5": Override(role="illustrative", summary="Model-written sandbox code: SUBMIT the answer"),
    "api/modules/RLM#13": {"summary": "A pandas DataFrame wrapper that RLM can load inside its sandbox"},
    "api/modules/RLM#16": Override(
        role="illustrative",
        summary="Model-written sandbox code: crop an image, query a sub-LM, call a tool, SUBMIT",
    ),
    "api/modules/Module#doc3": {"summary": "set_lm on a Predict"},
    # ---- API: optimizers
    "api/optimizers/GEPA/overview#doc0": Override(
        role="illustrative",
        summary="GEPA's metric signature (gold, pred, trace, pred_name, pred_trace, program_trace)",
    ),
    "api/optimizers/GEPA/GEPA_Advanced#1": {"needs": {"files": ["./skills/prompt-engineering skill folder"]}},
    "api/optimizers/GEPA/GEPA_Advanced#3": Override(
        role="illustrative",
        summary="Signature of a custom instruction proposer (class or function)",
    ),
    "api/optimizers/GEPA/GEPA_Advanced#5": {
        "py_only_blocks": False,
        "add_additions": ["GEPA proposers and component selectors as Ruby callbacks"],
        "needs": {"services": ["ChromaDB collection instruction_guidelines"]},
    },
    "api/optimizers/GEPA/GEPA_Advanced#6": {
        "add_additions": ["GEPA proposers and component selectors as Ruby callbacks"],
    },
    "api/optimizers/GEPA/GEPA_Advanced#7": {
        "cannot": ["code_proposer rewrites a module's Python source (Flex-style programs)"],
    },
    "api/optimizers/GEPA/GEPA_Advanced#10": Override(
        role="illustrative",
        summary="Signature of a custom component selector",
    ),
    "api/optimizers/GEPA/GEPA_Advanced#11": {
        "add_additions": ["GEPA proposers and component selectors as Ruby callbacks"],
    },
    "api/optimizers/GEPA/GEPA_Advanced#12": {
        "add_additions": ["GEPA proposers and component selectors as Ruby callbacks"],
    },
    "api/optimizers/MIPROv2#0": {
        "needs": {"python_packages": ["datasets"]},
        "calls": "MIPROv2 auto=medium over GSM8K train: thousands of calls",
    },
    # ---- API: primitives, tools, utils
    "api/primitives/ToolCalls#doc0": {"summary": "Builds ToolCalls from a list of dicts", "calls": "0"},
    "api/primitives/Tool#doc0": {
        "summary": "Builds a Tool from a function and prints its JSON-schema args",
        "calls": "0",
    },
    "api/signatures/Signature#doc1": {
        "summary": "append_instructions returns a new signature holding both texts",
        "calls": "0",
    },
    "api/tools/Embeddings#doc0": {"summary": "Saves an Embeddings index and loads it back with from_saved"},
    "api/utils/Errors#0": {
        "summary": "Catches context-window, rate-limit and other LM errors and reads their attributes",
        "add_additions": ["Error attributes (model, provider, code, request_id, retry_after)"],
    },
    "api/utils/Errors#1": {
        "summary": "Re-raises retryable LM errors with is_retryable_lm_error",
        "notes": ["dspy-rb carries retryable on each DSPyError"],
    },
    "api/utils/configure#0": Override(role="illustrative", summary="dspy.configure(**kwargs) call form"),
    "api/utils/configure#3": {
        "notes": [
            "async_max_workers sizes asyncify's pool; dspy-rb has no asyncio and needs no equivalent",
            "track_usage: dspy-rb gives usage on every Call",
        ],
    },
    "api/utils/context#0": Override(role="illustrative", summary="dspy.context(**kwargs) block form"),
    # ---- community, faq, cheatsheet
    "community/upgrading-to-3-5#2": {
        "summary": "Before and after: ReAct's trajectory became history plus termination_reason",
        "add_additions": ["Ruby tools (ReAct)"],
    },
    "community/upgrading-to-3-5#3": {
        "summary": "Saves a ReAct/RLM History as JSON and resumes from it",
        "cannot": ["resumes an RLM (rlm) from a saved History"],
    },
    "community/normalized-lm-api-migration#5": {
        "summary": "Raises lm15's RateLimitError from inside an engine",
        "cannot": ["code that runs inside a Python engine"],
    },
    "community/normalized-lm-api-migration#7": {
        "summary": (
            "Formats a signature with an Image through ChatAdapter.format, edits the Prompt and prints its parts"
        ),
    },
    "faqs#0": {"summary": "Compiles a CoT program, saves its state and loads it into a fresh CoT"},
    "faqs#2": {
        "summary": "Points DSPy's disk cache at a folder through DSPY_CACHEDIR before import",
        "notes": ["dspy-rb sets it through DSPyRb.config.env, read when Python starts"],
    },
    "faqs#3": {"summary": "Turns DSPy's logger up to DEBUG"},
    "faqs#4": {"summary": "Turns DSPy's logger down to WARNING"},
    "cheatsheet#0": {"summary": "Calls Predict with a per-call config (rollout_id, temperature) to bypass the cache"},
    "cheatsheet#5": {"summary": "ColBERTv2 as the retrieval model, then Retrieve(k=3) for one query"},
    "cheatsheet#6": {"summary": "Runs two Predict calls through dspy.Parallel"},
    "cheatsheet#18": {"notes": ["uses dspy.HFModel and p.activated, both gone from DSPy 3.x: it fails in Python too"]},
    "cheatsheet#30": {
        "notes": [
            (
                "the reward checks len(pred.answer) == 1 (characters, not words), so the threshold is never met "
                "and all 3 attempts run"
            ),
        ],
        "calls": "3 CoT calls",
    },
    "cheatsheet#31": {
        "notes": ["same character-count reward as cheatsheet#30: all 3 attempts run, plus Refine's feedback calls"],
        "calls": "3 CoT calls + up to 2 feedback calls",
    },
    # ---- orphans
    "deep-dive/data-handling/examples#4": {"summary": "Assigns a new value to an Example field"},
    "deep-dive/data-handling/built-in-datasets#2": Override(
        role="illustrative",
        summary="Excerpt of DSPy's Dataset.train property",
    ),
    "deep-dive/data-handling/built-in-datasets#3": Override(
        role="illustrative",
        summary="Excerpt of DSPy's Dataset._shuffle_and_sample (with its return mis-indented)",
    ),
    "deep-dive/data-handling/loading-custom-data#2": {"role": "output"},
    "deep-dive/data-handling/loading-custom-data#4": {
        "summary": "Reads dataset.test, which raises AttributeError (the page shows the traceback on purpose)",
    },
    "tutorials/dataframe_rlm/cohort_analysis/cohort_analysis_demo#3": {"summary": "Shows the users table"},
    "tutorials/dataframe_rlm/cohort_analysis/cohort_analysis_demo#4": {"summary": "Shows the subscriptions table"},
    # ---- linked PAPILLON notebook
    "linked:papillon#1": {
        "summary": "Installs flashinfer and launches an SGLang server for Llama-3.1-8B on GPU 0",
        "role": "setup",
    },
    "linked:papillon#5": {"summary": "Shows three PUPA rows as a dataframe"},
    "linked:papillon#12": {
        "summary": "Loads the authors' optimized prompts with use_legacy_loading=True and evaluates",
        "notes": [
            (
                "use_legacy_loading no longer exists in DSPy 3.5.0 (Module.load takes path, allow_pickle, "
                "allow_unsafe_lm_state): it raises TypeError"
            ),
        ],
        "needs": {"files": ["papillon/optimized_prompts/llama_31_8b_instruct_prompt.json from the PAPILLON repo"]},
    },
    "linked:papillon#13": {"nondeterministic": ["reads stdin"]},
}

_V2: Final = (
    "written for DSPy 2.x: dspy.OpenAI (and, here, other 2.x names) no longer exist in 3.5.0, so it fails in Python too"
)

for _pg, _extra in {
    "linked:cs224u": (
        "Stanford CS224U homework hw_openqa.ipynb (cgpotts/cs224u HEAD 83059c8432d3); ColBERT index built locally"
    ),
    "linked:indic": "DSPy-Indic indicxlni.ipynb (saifulhaq95/DSPy-Indic HEAD 340aedd3d788)",
    "linked:colab-1KZR1sGTp_RLWUJPAiK1FKPKI-Qn9neUm": (
        "PII Masking demo (Colab, shared Drive file); imports MIPRO, gone in 3.x"
    ),
    "linked:colab-1CweVOu0qhTC0yOfW5QkLDRIKuAuWJKEr": (
        "Synthetic Data Generation (Colab); dspy.experimental.Synthesizer, gone in 3.x"
    ),
    "linked:colab-1GkAQKmw1XQgg5UNzzy8OncRe79V6pADB": "Self Discover (Colab)",
}.items():
    PAGE_NOTES[_pg] = {"all": {"cannot": [_V2]}, "note": _extra}

for _id, _s in {
    "api/modules/Module#doc0": "Module.map_named_predictors: maps a function over a program's predictors",
    "api/modules/Module#doc1": "Module.named_predictors: lists a two-predictor program's names (qa, summarize)",
    "api/modules/Module#doc2": "Module.predictors: counts a program's predictors",
    "api/modules/Module#doc3": "Module.set_lm: gives one Predict its own LM",
    "api/modules/Module#doc4": "Module: a program whose forward calls one Predict",
    "api/primitives/Example#doc0": "Example.copy: a copy with one field replaced",
    "api/primitives/Example#doc1": "Example.get: reads a field, with a default for a missing one",
    "api/primitives/Example#doc2": "Example.inputs: only the input fields",
    "api/primitives/Example#doc3": "Example.items: field name and value pairs",
    "api/primitives/Example#doc4": "Example.keys: field names",
    "api/primitives/Example#doc5": "Example.labels: only the label fields",
    "api/primitives/Example#doc6": "Example.toDict: the fields as a dict",
    "api/primitives/Example#doc7": "Example.values: field values",
    "api/primitives/Example#doc8": "Example.with_inputs: marks inputs, then reads inputs and labels",
    "api/primitives/Example#doc9": "Example.without: drops a field",
    "api/primitives/Example#doc10": "Example: builds one, reads fields and marks inputs",
    "api/primitives/Example#doc11": "Example: builds one from a dict record",
    "api/primitives/Example#doc12": "Example: a multi-field example with inputs marked",
    "api/primitives/Example#doc13": "Example: a small trainset and its inputs",
    "api/primitives/Example#doc14": "Example: an exact-match metric over an Example and a Prediction",
    "api/primitives/Example#doc15": "Example: membership and get with a default",
}.items():
    OVERRIDES.setdefault(_id, {})["summary"] = _s

OVERRIDES["tutorials/ai_text_game#1"] = {
    "drop_features": ["Enum"],
    "summary": "Game state as dataclasses and Enums, rich console output, save and load of game files",
}
OVERRIDES["api/optimizers/GEPA/GEPA_Advanced#6"] = {
    "py_only_blocks": False,
    "add_additions": ["GEPA proposers and component selectors as Ruby callbacks"],
    "summary": "A proposer that manages its own Gemini LM inside dspy.context",
}
