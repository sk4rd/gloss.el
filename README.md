<p align="center">
  <img src="assets/banner.png" width="750" alt="gloss.el">
</p>

<p align="center">
  <strong>Don't understand a piece of code? Mark it and ask.</strong>
</p>

<p align="center">
  <a href="#how-it-works">How it works</a> ·
  <a href="#setup">Setup</a> ·
  <a href="#choose-your-ai">Choose your AI</a> ·
  <a href="#what-the-ai-sees">Privacy</a> ·
  <a href="https://github.com/sk4rd/gloss.el">GitHub mirror</a>
</p>

Mark a word, a line or an error in Emacs, press one key and ask your question.
Gloss reads the code around it, so you learn what it means *here*. The answer
opens beside your code, and you never leave your editor.

![A marked &str in a Rust function, with the answer to “Why not String here?” beside it](assets/gloss.png)

## How it works

1. **Mark** anything: code, a compiler error, a diff or documentation. With no
   selection, Gloss uses the word at the cursor.
2. **Ask** with <kbd>C-c ?</kbd>. Type a question, or press <kbd>RET</kbd> for an
   explanation.
3. **Go on.** Press <kbd>a</kbd> to ask more, or <kbd>q</kbd> to return to your code.
   Don't know a word in the answer? Mark it there and press <kbd>a</kbd>.

**It explains. It doesn't write your code.** Ask for a fix and you get the cause
and a hint. Gloss never edits your files.

**It won't spoil your practice.** During a [dojo.el](https://github.com/sk4rd/dojo.el)
kata, Gloss explains words and errors but only hints at the solution.

**It works with the AI you already have.** Use Claude, Codex or another tool you
are signed in to, an API key, or a local model.

**It stays small.** One command and no chat history. The only other package it needs
is [clankers.el](https://github.com/sk4rd/clankers.el), which talks to the AI.

## Setup

You need Emacs 29.1 or later and one AI from the [list below](#choose-your-ai).

With Emacs 30 or later, add this to your `init.el`:

```elisp
(use-package clankers
  :vc (:url "https://github.com/sk4rd/clankers.el"))

(use-package gloss
  :vc (:url "https://github.com/sk4rd/gloss.el")
  :bind* ("C-c ?" . gloss-ask))
```

With Emacs 29, clone both repositories first:

```sh
git clone https://github.com/sk4rd/clankers.el ~/.emacs.d/site-lisp/clankers
git clone https://github.com/sk4rd/gloss.el ~/.emacs.d/site-lisp/gloss
```

```elisp
(add-to-list 'load-path (expand-file-name "site-lisp/clankers" user-emacs-directory))
(add-to-list 'load-path (expand-file-name "site-lisp/gloss" user-emacs-directory))
(require 'gloss)
(require 'bind-key)
(bind-key* "C-c ?" #'gloss-ask)
```

Restart Emacs, mark something and press <kbd>C-c ?</kbd>. The first time, Gloss
asks which AI to use and shows which ones are ready.

## Choose your AI

In an answer, press <kbd>p</kbd> to choose the AI, its model and its effort, which is
how long it thinks. Before the first answer, use `M-x gloss-settings`. Your choice
counts for Gloss only. To choose one AI for every package that uses Clankers, run
`M-x clankers-menu`.

| You have | Choose | You need |
| --- | --- | --- |
| A subscription or a signed-in tool | `claude`, `codex`, `opencode`, `antigravity` | The tool's command |
| An API key | `openai`, `anthropic`, `gemini`, `deepseek`, `mistral`, `groq`, `openrouter` | `curl` 7.76 or later |
| A model on your computer | `ollama`, `lmstudio`, `llamacpp` | `curl` and the running server |

Gloss finds an API key in its usual environment variable, such as
`OPENAI_API_KEY`, in your desktop keyring or in `auth-source`. Otherwise it asks, and
offers to save the key in the keyring. The same menu adds a second account and sets
fast mode where the AI has one.

If an AI fails, for example at a usage limit, press <kbd>c</kbd> to try again, sign in
or ask another AI.

<details>
<summary><strong>Add any other AI</strong></summary>

Any OpenAI-compatible API works. Leave out `:key-env` if it needs no key.

```elisp
(clankers-define-provider 'my-server
  :url "https://ai.example.com/v1" :key-env "MY_API_KEY")
```

So does any program that reads a question and prints an answer. If it doesn't
read standard input, put the symbol `prompt` where the question belongs.

```elisp
(clankers-define-provider 'my-tool :command '("my-tool" "--ask" prompt))
```

The text you mark may come from anyone, so choose a program that cannot run
commands or read files. Otherwise add `:reads-files t`, and you will get a warning.

</details>

<details>
<summary><strong>Change how it answers in one mode</strong></summary>

Set `gloss-extra-instructions` in a buffer to a string, or to a function that
returns one.

```elisp
(add-hook 'rust-ts-mode-hook
          (lambda () (setq-local gloss-extra-instructions "Compare with C.")))
```

</details>

## What the AI sees

- Your question and earlier questions about the same text.
- The file name, without its folder, and the type of file.
- During a Dojo kata, its title and instructions.
- Your selection and the definition around it. Without one, 15 lines on each side.

Surrounding text is limited to about 6,000 characters (`gloss-context-limit`).
Gloss refuses files that look private, such as `.env` and SSH keys. It saves no
questions or answers. Your AI provider may.

Command-line tools can often read files. Clankers turns that off for `claude`, `codex`,
`opencode` and `antigravity`.

## See also

From the same author: [dojo.el](https://github.com/sk4rd/dojo.el) to practice writing code
yourself, and [golem.el](https://git.sk4rd.com/miko/golem.el), a coding agent whose changes
Gloss can explain. For AI chat in Emacs, try [gptel](https://github.com/karthink/gptel).

<details>
<summary><strong>Run the tests</strong></summary>

They need `clankers.el`, but no AI or network.

```sh
emacs -Q --batch -L ../clankers.el -L . -l test/gloss-test.el -f ert-run-tests-batch-and-exit
```

</details>

[MIT license](LICENSE)
