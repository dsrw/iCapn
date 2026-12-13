"""mlx_lm lora with MLX memory capped, so training fails or slows inside its budget instead of
pushing the Mac into swap (an uncapped run stalled overnight with swap full).
usage: .venv-mlx/bin/python -I train/lora_capped.py --mem-gb 9 <mlx_lm lora args...>"""
import sys

import mlx.core as mx

args = sys.argv[1:]
gb = 9.0
if args[:1] == ["--mem-gb"]:
    gb, args = float(args[1]), args[2:]
mx.set_memory_limit(int(gb * (1 << 30)))
mx.set_cache_limit(1 << 30)  # MLX keeps freed buffers for reuse; cap that pool at 1 GB
from mlx_lm import lora  # noqa: E402

sys.argv = ["mlx_lm.lora"] + args
lora.main()
