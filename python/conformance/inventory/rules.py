"""The analysis's rules: what each pattern in a docs example's code means, and what each finding asks of dspy-rb.

Patterns are read from the code as text, comments stripped; the analysis and the docs inventory's overrides apply them.
"""

import builtins
import re
import sys
from typing import Final

# A fence's languages: Python, shell, and the output a page shows.
PY: Final = frozenset({"python", "py", "doctest", "pycon"})
SH: Final = frozenset({"bash", "sh", "shell", "shell-magic", "console"})
OUTPUT_LANGS: Final = frozenset({"text", "json", "javascript", "xml", "output", "txt"})

# Each feature by the pattern that finds it in an example's code, in the order an example lists them.
FEATURES: Final = {
    # LM and settings
    "LM": r"dspy\.LM\s*\(|\bLM\s*\(\s*(model=)?['\"]",
    "configure": r"dspy\.(settings\.)?configure\s*\(|settings\.configure\(",
    "context": r"dspy\.context\s*\(",
    "settings read": r"dspy\.settings\.(lm|track_usage|experimental)\b",
    "direct LM call": r"(?<![\w.])(lm|[a-z0-9_]+_lm|self\.untrusted_model|untrusted_model)\((?!\))",
    "LM history/cost": r"\blm\.history\b|\.copy\(prompt_cache",
    "api_key in code": r"api_key\s*=",
    "api_base": r"api_base\s*=",
    "LM engine object": r"def complete\(self,\s*request|dspy\.LM\([^)]*\bengine\s*=\s*[A-Z]|async_engine\s*=",
    "lm15 provider registration": r"lm15\.register_provider|ProviderDefinition",
    "lm15 value objects": r"dspy\.lm15\.|from dspy\.lm15|from dspy import lm15",
    "prompt caching": r"prompt_cache\s*=|CacheConfig|cache_control_injection_points",
    "LM routing": r"route\s*=\s*['\"]fallback",
    "model_type": r"model_type\s*=",
    # signatures
    "string signature": (
        r"(Predict|ChainOfThought|ReAct|RLM|Flex|Signature|BestOfN|"
        r"Refine)\s*\(\s*(signature\s*=\s*)?f?['\"][^'\"]*->"
    ),
    "typed string signature": (
        r"(Predict|ChainOfThought|ReAct|RLM|Flex|Signature)\s*\(\s*(signature\s*=\s*)?f?['\"][^'\"]*->[^'\"]*:\s*[\w"
        r".\[{]|(Predict|ChainOfThought|ReAct|RLM|Flex|Signature)\s*\(\s*f?['\"][^'\"]*:\s*[\w.\[{][^'\"]*->"
    ),
    "class signature": r"class\s+\w+\s*\(\s*(dspy\.)?Signature\s*\)",
    "InputField/OutputField": r"(Input|Output)Field\s*\(",
    "field desc": r"(Input|Output)Field\s*\([^)]*desc(ription)?\s*=",
    ("signature instructions arg"): (
        r"dspy\.Signature\s*\(\s*f?['\"][^'\"]*['\"]\s*,|dspy\.Signature\(\s*\{[\s\S]*\}\s*,\s*['\"]"
    ),
    "signature dict form": r"dspy\.Signature\s*\(\s*\{|make_signature\(",
    "signature editing": (
        r"\b\w*(Sig|sig|signature)\w*\.(append|prepend|insert|delete|"
        r"with_updated_fields|append_instructions|with_instructions)\s*\("
    ),
    "signature introspection": r"\.signature\.instructions|\.fields\.keys\(\)|\.instructions\b(?!\s*=)",
    "Literal": r"\bLiteral\[",
    "Optional": r"\bOptional\[",
    "list/dict types": r":\s*(list|dict|List|Dict)\[|->\s*\w+\s*:\s*list\[|haikus\s*:\s*list",
    "bool/int/float types": r":\s*(bool|int|float)\s*(=|,|->|\)|$)",
    "pydantic model": r"\(BaseModel\)|pydantic",
    "Enum": r"\((str,\s*)?Enum\)|enum\.Enum",
    "Any/Annotated/bare containers": (
        r"Annotated\[|list\[dict\]\s*=\s*dspy|:\s*dict\s*=\s*dspy|"
        r"dict\[str,\s*Any\]'|Any\]\s*=\s*dspy\.|:\s*Any\s*=\s*dspy\."
    ),
    # modules
    "Predict": r"(?<![\w])Predict\s*\(",
    "ChainOfThought": r"ChainOfThought\s*\(",
    "ReAct": r"(?<![\w])ReAct\s*\(",
    "RLM": r"dspy\.RLM\s*\(|\bRLM\s*\(",
    "Flex": r"dspy\.Flex\s*\(",
    "Refine": r"\bRefine\s*\(",
    "BestOfN": r"\bBestOfN\s*\(",
    "MultiChainComparison/majority": r"MultiChainComparison|dspy\.majority",
    "Parallel/batch": r"\bParallel\s*\(|\.batch\s*\(",
    "KNN": r"(?<![\w])KNN\s*\(",
    "custom Module": r"class\s+\w+\s*\(\s*dspy\.Module\s*\)|\(dspy\.Module\):",
    "forward returns non-Prediction": r"return\s+self\.\w+\(.*\)\.\w+\s*$|return\s*\[\s*\n?\s*self\.verify",
    "named_predictors": r"named_predictors|\.predictors\(\)|map_named_predictors",
    "set_lm/get_lm": r"\.set_lm\(|\.get_lm\(\)|\.lm\s*=\s*",
    "deepcopy": r"\.deepcopy\(\)|reset_copy\(\)",
    "demos": r"\.demos\b|\bdemos\s*=",
    "per-call config": (
        r"[(,]\s*config\s*=\s*\{|(Predict|ChainOfThought)\([^)]*\b(temperature|"
        r"n|max_tokens|rollout_id)\s*="
    ),
    "per-call lm": r"(?<!configure)(?<!context)\((?=[^()]*\w+\s*=)[^()]*\blm\s*=\s*(dspy\.LM|\w)",
    "positional predictor call": r"factuality_judge\(statement\)|program\(\s*['\"]What is the capital",
    # async, streaming
    "acall/aforward": r"\.acall\s*\(|async def aforward",
    "asyncify/syncify": r"asyncify|syncify",
    "asyncio": r"\basyncio\b",
    "streamify": r"streamify",
    "StreamListener": r"StreamListener",
    "status messages": r"StatusMessageProvider|StatusMessage\b",
    # types
    "Image": r"dspy\.Image\b|\bImage\.from_",
    "Audio": r"dspy\.Audio\b",
    "File": r"dspy\.File\b",
    "History": r"dspy\.History\b|result\.history|\.history\.messages",
    "Code type": r"dspy\.Code\[",
    "BoundingBox": r"BoundingBox",
    "Citations/Document": r"\b(Citations|Document)\b(?!s)",
    "Decision types": r"\b(Noul|Score|Choice)\[|set_criteria|\.fields\[\"\w+\"\]\s*=",
    "Reasoning type": r"dspy\.Reasoning\b",
    "SandboxSerializable": r"SandboxSerializable|rlm_preview",
    # tools
    "Tool": r"dspy\.Tool\s*\(|(?<![\w.])Tool\s*\(|Tool\.from_|tools\s*=\s*[\[{\w]",
    "ToolCalls": r"ToolCalls",
    "native function calling": r"use_native_function_calling|parallel_tool_calls",
    "async tools": r"allow_tool_async_sync_conversion",
    "MCP": r"from_mcp_tool|\bmcp\b|MCPServer|stdio_client",
    "LangChain tool": r"from_langchain|langchain",
    "interpreter": r"PythonInterpreter|LocalInterpreter|InterpreterPool|interpreter_factory",
    # retrieval
    "Embedder": r"Embedder\s*\(",
    "Embeddings": r"Embeddings\s*\(|retrievers\.Embeddings|Embeddings\.from_saved",
    "ColBERTv2": r"ColBERTv2",
    "Retrieve/rm": r"dspy\.Retrieve\s*\(|\brm\s*=\s*\w",
    # data
    "Example": r"dspy\.Example\s*\(|(?<![\w.])Example\s*\(",
    "Example API": r"\.with_inputs\(|\.inputs\(\)|\.labels\(\)|\.without\(|\.toDict\(\)|\.copy\(answer",
    "dspy.datasets": r"dspy\.datasets|DataLoader\(|from dspy\.datasets",
    "dspy.utils.download": r"from dspy\.utils import download|\bdownload\(\s*['\"]https",
    "HF datasets": r"load_dataset\(|from datasets import",
    # evaluation
    "Evaluate": r"(?<![\w])Evaluate\s*\(|evaluate\.Evaluate",
    "metric function": (
        r"def \w*(metric|score|recall|match|correct|reward|answer|"
        r"judge|similarity)\w*\s*\(\s*(gold|example|x|args|sample)\b|"
        r"metric\s*=\s*\(?lambda|def compute_\w+\(gold"
    ),
    "built-in metric": (
        r"SemanticF1|answer_exact_match|answer_passage_match|CompleteAndGrounded|"
        r"(?<!def )gsm8k_metric|dataset\.metric"
    ),
    "feedback metric": r"feedback\s*=|ScoreWithFeedback|pred_name",
    "EvaluationResult": r"result\.score\b|result\.results\b",
    # optimizers
    "GEPA": r"\bGEPA\s*\(",
    "MIPROv2": r"MIPROv2\s*\(",
    "BootstrapFewShot": r"BootstrapFewShot\s*\(",
    "BootstrapFewShotWithRandomSearch": r"BootstrapFewShotWithRandomSearch\s*\(|BootstrapRS\s*\(",
    "BootstrapFewShotWithOptuna": r"BootstrapFewShotWithOptuna\s*\(",
    "LabeledFewShot": r"LabeledFewShot\s*\(",
    "COPRO": r"COPRO\s*\(",
    "SIMBA": r"SIMBA\s*\(",
    "KNNFewShot": r"KNNFewShot\s*\(",
    "Ensemble": r"(?<![\w])Ensemble\s*\(",
    "BetterTogether": r"BetterTogether\s*\(",
    "BootstrapFinetune": r"BootstrapFinetune\s*\(",
    "ReAnchor": r"ReAnchor\s*\(",
    "GRPO (Arbor)": r"ArborGRPO|\bGRPO\s*\(",
    "compile": r"\.compile\s*\(",
    "GEPA proposers/selectors": r"instruction_proposer|component_selector|code_proposer|InstructionProposer|ProposalFn",
    "optimizer results": r"detailed_results",
    # saving
    "save": r"\.save\s*\(",
    "load": r"(?<!json)(?<!pickle)(?<!yaml)\.load\s*\(|dspy\.load\s*\(",
    "pickle/cloudpickle": r"\.pkl\b|allow_pickle|save_program\s*=\s*True|modules_to_serialize|dspy\.load\(",
    # debugging, caching, callbacks, logging
    "inspect_history": r"inspect_history",
    "usage tracking": r"get_lm_usage|track_usage",
    "cache option": r"cache\s*=\s*(False|True)",
    "configure_cache": r"configure_cache",
    "custom Cache": r"dspy\.clients\.Cache|dspy\.cache\s*=",
    "callbacks": r"BaseCallback|callbacks\s*=\s*\[",
    "logging": r"enable_logging|disable_logging|logging\.getLogger\([\"']dspy|litellm_logging|DeprecationWarning",
    "errors": r"dspy\.(LM\w*Error|ContextWindowExceededError|is_retryable_lm_error|AdapterParseError)",
    "MLflow": r"mlflow",
    # adapters
    "ChatAdapter": r"ChatAdapter\s*\(",
    "JSONAdapter": r"JSONAdapter\s*\(",
    "XMLAdapter": r"XMLAdapter\s*\(",
    "TwoStepAdapter": r"TwoStepAdapter",
    "Adapter.format/Prompt": r"\.format\(\s*\n?\s*dspy\.Signature|from dspy\.adapters import Prompt|Prompt\(",
    # finetuning / local
    "local model provider": r"LocalProvider|\.launch\(\)|\.kill\(\)|local:",
    "GPU": r"CUDA|cuda|torch|sglang|flashinfer|per_device_train_batch_size|arbor",
    # plain-python side effects
    "interactive input": r"(?<![\w.])input\(",
    "randomness": r"\brandom\.(choice|choices|sample|rand|shuffle)\b|np\.random|random\.Random\(",
    "clock": r"time\.time\(\)|datetime\.now\(|time\.sleep",
    "web requests": r"requests\.(get|post)\(|urllib|httpx",
}
FEATURE_RE: Final = {name: re.compile(pattern, re.MULTILINE) for name, pattern in FEATURES.items()}

PROVIDER_RE: Final = re.compile(
    r"['\"](openai|anthropic|gemini|ollama_chat|openrouter|"
    r"together_ai|groq|databricks|azure|bedrock|vertex_ai|deepseek|"
    r"hosted_vllm|cohere|custom|company|typesafe|<provider>|"
    r"<your_provider>|your-provider|sglang)[/:]([^'\"]*)['\"]|"
    r"['\"](pi)()['\"]",
)
BARE_OPENAI: Final = re.compile(r"['\"](gpt-[\w.-]+|o3-mini)['\"]")
KEYS: Final = {
    "openai": "OPENAI_API_KEY",
    "anthropic": "ANTHROPIC_API_KEY",
    "gemini": "GEMINI_API_KEY",
    "openrouter": "OPENROUTER_API_KEY",
    "typesafe": "TYPESAFE_API_KEY",
    "cohere": "COHERE_API_KEY",
    "bedrock": "AWS credentials",
    "azure": "AZURE_API_KEY",
    "together_ai": "TOGETHERAI_API_KEY",
}
SERVICES: Final = [
    ("ColBERTv2 server 20.102.90.50:2017 (public demo, often down)", r"20\.102\.90\.50|ColBERTv2\("),
    ("Wikipedia API (wikipedia package)", r"import wikipedia|wikipedia\.(search|page)"),
    ("MLflow tracking server (localhost:5000)", r"mlflow\.set_tracking_uri|mlflow (ui|server)|mlflow\.dspy"),
    ("Tavily search API", r"Tavily"),
    ("fal.ai image API", r"fal_client"),
    ("GitHub API", r"api\.github\.com"),
    ("Yahoo Finance (yfinance, LangChain tool)", r"yfinance|YahooFinance"),
    ("mem0 memory (its own OpenAI LLM and embedding calls)", r"mem0|Memory\.from_config"),
    ("an MCP server process (stdio)", r"StdioServerParameters|mcp\.run\(\)"),
    ("FastAPI/uvicorn server", r"FastAPI|uvicorn"),
    ("MLflow model server", r"mlflow models serve|invocations"),
    ("Docker", r"docker run|build-docker"),
    ("Arbor training server", r"arbor"),
    ("SGLang inference server", r"sglang"),
    ("Deno (PythonInterpreter sandbox)", r"PythonInterpreter|dspy\.RLM|dspy\.Flex|RLM\(|InterpreterPool|dspy\[deno\]"),
    ("ChromaDB", r"chromadb"),
    ("Inspect AI / ControlArena (sandboxed evals)", r"control_arena|inspect_ai"),
    ("AlfWorld/TextWorld environment", r"alfworld|AlfWorld"),
    ("OpenAI TTS API (direct, not through DSPy)", r"audio\.speech\.create"),
    ("Hugging Face Hub", r"load_dataset\(|from_huggingface|huggingface\.co|SentenceTransformer"),
    ("web pages scraped live", r"BeautifulSoup|html2text"),
    ("the `pi` CLI", r"\"pi\", \"--print\""),
    ("Jev (typesafe) decision API", r"typesafe:"),
    (
        "an OpenAI-compatible endpoint you host",
        r"your-provider\.example|models\.company\.example|<provider>|<your_provider>",
    ),
]
SERVICE_RE: Final = [(name, re.compile(pattern)) for name, pattern in SERVICES]
DATASETS: Final = [
    ("HF vincentkoc/hover-parquet", r"hover-parquet"),
    ("HF hover-nlp/hover", r"hover-nlp/hover"),
    ("HF PolyAI/banking77", r"banking77"),
    ("HF AudioLLMs/spoken_squad_test", r"spoken_squad"),
    ("HF myleslinder/crema-d", r"crema-d"),
    ("HF AI-MO/aimo-validation-aime (+ test split)", r"aimo-validation"),
    ("HF Columbia-NLP/PUPA", r"Columbia-NLP/PUPA"),
    ("HF CoNLL-2003", r"conll"),
    ("dspy cache: ragqa_arena_tech_examples.jsonl", r"ragqa_arena_tech_examples"),
    ("dspy cache: ragqa_arena_tech_corpus.jsonl (28,436 docs)", r"ragqa_arena_tech_corpus"),
    ("dspy cache: wiki.abstracts.2017 (5.2M abstracts)", r"wiki\.abstracts\.2017"),
    ("HF bytedance-research/ToolHop", r"ToolHop"),
    ("dspy.datasets.MATH (hendrycks/math)", r"MATH\(subset|hendrycks"),
    ("dspy.datasets.GSM8K", r"GSM8K\(\)"),
    ("dspy.datasets.HotPotQA", r"HotPotQA\("),
    ("dspy.datasets.AlfWorld", r"AlfWorld\(\)"),
    ("llama-prompt-ops facility-support dataset.json", r"facility-support-analyzer"),
    ("haiku_examples.jsonl (gist, 800 rows)", r"haiku_examples\.jsonl"),
    ("ControlArena APPS backdoor dataset", r"get_dataset|apps_setting"),
    ("local sample.csv", r"sample\.csv"),
    ("generated cohort parquet files", r"\.parquet"),
]
DATASET_RE: Final = [(name, re.compile(pattern)) for name, pattern in DATASETS]
FILE_RE: Final = re.compile(
    r"open\(\s*['\"]([^'\"]+)['\"]|read_csv\(\s*['\"]([^'\"]+)|"
    r"from_path\(\s*['\"]([^'\"]+)|dspy\.Image\(\s*['\"]([^'\"]+\.(?:png|"
    r"jpg))",
)
STDLIB: Final = set(sys.stdlib_module_names) | {"dspy", "__future__"}
IMPORT_RE: Final = re.compile(r"^\s*(?:from\s+([\w.]+)\s+import|import\s+([\w.]+))", re.MULTILINE)

# Names a block may use undefined: Python's own, and a notebook's.
BUILTINS: Final = set(dir(builtins)) | {"display", "get_ipython", "__name__", "_"}

# What dspy-rb must add before an example with each feature runs; None for a feature that needs nothing.
ADDITION: Final[dict[str, str | None]] = {
    "ReAct": "Ruby tools (ReAct)",
    "Tool": "Ruby tools (ReAct)",
    "ToolCalls": "Ruby tools (ReAct)",
    "async tools": "Ruby tools (ReAct)",
    "native function calling": "Ruby tools (ReAct)",
    "Evaluate": "Evaluate (dspy.Evaluate, EvaluationResult)",
    "EvaluationResult": "Evaluate (dspy.Evaluate, EvaluationResult)",
    "built-in metric": "DSPy's built-in metrics (SemanticF1, answer_exact_match, ...)",
    "GEPA": "Optimizer: GEPA",
    "MIPROv2": "Optimizer: MIPROv2",
    "BootstrapFewShot": "Optimizer: BootstrapFewShot",
    "BootstrapFewShotWithRandomSearch": "Optimizer: BootstrapFewShotWithRandomSearch",
    "BootstrapFewShotWithOptuna": "Optimizer: BootstrapFewShotWithOptuna",
    "LabeledFewShot": "Optimizer: LabeledFewShot",
    "COPRO": "Optimizer: COPRO",
    "SIMBA": "Optimizer: SIMBA",
    "KNNFewShot": "Optimizer: KNNFewShot",
    "Ensemble": "Optimizer: Ensemble",
    "BetterTogether": "Optimizer: BetterTogether",
    "ReAnchor": "Optimizer: ReAnchor (experimental)",
    "GEPA proposers/selectors": "Optimizer: GEPA",
    "optimizer results": "Optimizer: GEPA",
    "save": "Saving and loading (DSPy JSON state)",
    "load": "Saving and loading (DSPy JSON state)",
    "streamify": "Streaming",
    "StreamListener": "Streaming",
    "status messages": "Streaming",
    "acall/aforward": "Async API",
    "asyncify/syncify": "Async API",
    "configure_cache": "Cache settings (configure_cache)",
    "callbacks": "DSPy callbacks in Ruby (BaseCallback)",
    "MCP": "MCP tools",
    "Image": "Multimodal types (Image, Audio, File)",
    "Audio": "Multimodal types (Image, Audio, File)",
    "File": "Multimodal types (Image, Audio, File)",
    "History": "History type",
    "pydantic model": "Pydantic models and Enums from Ruby",
    "Enum": "Pydantic models and Enums from Ruby",
    "Any/Annotated/bare containers": "More field types (Any, Annotated, bare list/dict)",
    "Code type": "More field types (Code, BoundingBox, Citations, Document)",
    "BoundingBox": "More field types (Code, BoundingBox, Citations, Document)",
    "Citations/Document": "More field types (Code, BoundingBox, Citations, Document)",
    "Reasoning type": "More field types (Code, BoundingBox, Citations, Document)",
    "Decision types": "Experimental decision types and Jev (Noul, Score, Choice)",
    "demos": "Demos (few-shot examples on predictors)",
    "per-call config": "Per-predictor and per-call config",
    "set_lm/get_lm": "Per-predictor LM (set_lm, get_lm)",
    "direct LM call": "Direct LM calls, LM history and cost",
    "LM history/cost": "Direct LM calls, LM history and cost",
    "inspect_history": "inspect_history",
    "Example API": "Example primitive",
    "Example": "Example primitive",
    "dspy.datasets": "dspy.datasets loaders and dspy.utils.download",
    "dspy.utils.download": "dspy.datasets loaders and dspy.utils.download",
    "Embedder": "Retrieval objects (Embedder, Embeddings, ColBERTv2, Retrieve)",
    "Embeddings": "Retrieval objects (Embedder, Embeddings, ColBERTv2, Retrieve)",
    "ColBERTv2": "Retrieval objects (Embedder, Embeddings, ColBERTv2, Retrieve)",
    "Retrieve/rm": "Retrieval objects (Embedder, Embeddings, ColBERTv2, Retrieve)",
    "KNN": "Retrieval objects (Embedder, Embeddings, ColBERTv2, Retrieve)",
    "Refine": "Refine and BestOfN (Ruby reward functions)",
    "BestOfN": "Refine and BestOfN (Ruby reward functions)",
    "MultiChainComparison/majority": "MultiChainComparison and majority",
    "Parallel/batch": "Parallel and batch",
    "signature editing": "Signature editing API",
    "signature dict form": None,
    "settings read": "Settings introspection",
    "logging": "Logging controls",
    "MLflow": "MLflow integration in the Python process",
    "Adapter.format/Prompt": "Adapter format and Prompt API",
    "prompt caching": "lm15 option objects (CacheConfig)",
    "lm15 value objects": "lm15 option objects (CacheConfig)",
    "deepcopy": None,
    "named_predictors": None,
    "usage tracking": None,
}

# Why an example with each feature cannot run from Ruby.
CANNOT: Final = {
    "RLM": "RLM runs model-written Python in DSPy's Deno sandbox; Python by design (design v4.1 non-goals: never)",
    "Flex": "Flex is optimizable Python module source; Python by design (design v4.1: never)",
    "interpreter": "a Python interpreter sandbox (PythonInterpreter/LocalInterpreter/InterpreterPool) has no Ruby role",
    "SandboxSerializable": "a SandboxSerializable is Python code that runs inside RLM's sandbox",
    "TwoStepAdapter": "TwoStepAdapter is deprecated in 3.5 and removed in 3.6 (design v4.1: never)",
    ("BootstrapFinetune"): (
        "BootstrapFinetune trains model weights (design v4.1: never; needs GPUs or a provider's finetuning)"
    ),
    "GRPO (Arbor)": "Arbor GRPO is RL weight training on local GPUs (design v4.1: never)",
    "local model provider": "LocalProvider launches and finetunes a local model (design v4.1: never)",
    ("LM engine object"): (
        "a custom engine is a Python object DSPy calls (design v4.1: never; attach mode could host one)"
    ),
    "lm15 provider registration": "registering an lm15 provider is Python code in DSPy's process (design v4.1: never)",
    "custom Cache": "a custom Cache is a Python subclass",
    "LangChain tool": "a LangChain tool is a Python object",
    "pickle/cloudpickle": "pickle and cloudpickle save Python objects; a Ruby program has none (design v4.1: never)",
}

# Python-only libraries whose results a Ruby port would not reproduce.
PY_ONLY_LIBS: Final = {
    "spacy": "spaCy",
    "torch": "PyTorch",
    "torchaudio": "torchaudio",
    "bm25s": "bm25s",
    "Stemmer": "PyStemmer",
    "sentence_transformers": "sentence-transformers",
    "control_arena": "ControlArena",
    "inspect_ai": "Inspect AI",
    "func_timeout": "func_timeout over the dataset's own Python functions",
    "alfworld": "AlfWorld",
    "faiss": "FAISS",
    "gepa": "gepa internals",
    "langchain_community": "LangChain",
    "langchain": "LangChain",
    "mem0": "mem0",
    "arbor": "Arbor",
    "pandera": "pandera",
}

# How far a coverage is from running, so a continued block's worse coverage carries over.
SEVERITY: Final = {"runs": 0, "runs-ruby-port": 1, "needs-addition": 2, "cannot": 3}
