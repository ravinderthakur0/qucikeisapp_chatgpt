package com.example.data.research

// Model numbers follow this append-only order. Keep existing positions when adding models.
// File sizes, revisions and SHA-256 values come from the publishers’ Hugging Face LFS metadata.
internal val researchModels = listOf(
    DownloadableModel(
        "qwen3-06b", "Qwen3 0.6B (Direct)", "Qwen", "600M", "INT4", 347251840L,
        1400000000L, "Multilingual", "apache-2.0", 600,
        "https://huggingface.co/litert-community/Qwen3-0.6B-int4/resolve/01d8620f3233a158edc2aa2c84f5d5e3fa0c02c0/qwen3_0.6b_nothink_q4_block32_ekv1280.litertlm",
        "2df6821ec12702dafd33915e7a1a1adc7c4b053f3672fd9555dfaf3a114c4139"
    ),
    DownloadableModel(
        "smollm2-135m", "SmolLM2 135M", "Hugging Face", "135M", "INT8", 142819328L,
        1000000000L, "English", "apache-2.0", 135,
        "https://huggingface.co/litert-community/SmolLM2-135M-Instruct/resolve/f7e76881373410af03873a1d92e939495ba98f7b/SmolLM2_135M_Instruct.litertlm",
        "ccdc5c85735743f081b7d44ca309cab569f76c0f2f0e8e163449a63721969c37"
    ),
    DownloadableModel(
        "smollm2-360m", "SmolLM2 360M", "Hugging Face", "360M", "INT8", 373719040L,
        1200000000L, "English", "apache-2.0", 360,
        "https://huggingface.co/litert-community/SmolLM2-360M-Instruct/resolve/327625a06971d1333da38549f7680e30ced80a6e/SmolLM2_360M_instruct.litertlm",
        "8e2834da211b439751af968ed650febdde5a8cb8d88bc6c1a3059f049caa5c2e"
    ),
    DownloadableModel(
        "granite-350m", "Granite 4.0 350M", "IBM", "350M", "INT8", 468209584L,
        1300000000L, "See model card", "apache-2.0", 350,
        "https://huggingface.co/litert-community/granite-4.0-350m-litert-lm/resolve/6f1e9bce89b174930a79de82d0dcdede708f8c34/granite-4.0-350m_q8_ekv1280.litertlm",
        "c8e9a29493f62b7c44461fb36980987c4c1454c75e95f57ba0539a8edc9dce76"
    ),
    DownloadableModel(
        "qwen3-06b-int4", "Qwen3 0.6B (Dynamic)", "Qwen", "600M", "INT4", 343490560L,
        1500000000L, "Multilingual", "apache-2.0", 600,
        "https://huggingface.co/litert-community/Qwen3-0.6B/resolve/8d42ab5f1db14cad987fac57aeb17d070f9e180d/Qwen3-0.6B_dynamic_wi4b32_afp32.litertlm",
        "bf1aba9ce8d963124407353c6aa4cbf72eba78db21ae133de983eac672ce83e0"
    ),
    DownloadableModel(
        "qwen3-06b-int8", "Qwen3 0.6B (Standard)", "Qwen", "600M", "INT8", 613722264L,
        1800000000L, "Multilingual", "apache-2.0", 600,
        "https://huggingface.co/litert-community/Qwen3-0.6B/resolve/8d42ab5f1db14cad987fac57aeb17d070f9e180d/Qwen3-0.6B.litertlm",
        "c5f39b4191926786c3e6668b62af4d6eb15248dfc7a5348252a9b406f33f2108"
    ),
    DownloadableModel(
        "qwen3-06b-think", "Qwen3 0.6B (Reasoning)", "Qwen", "600M", "INT4", 347251840L,
        1500000000L, "Multilingual", "apache-2.0", 600,
        "https://huggingface.co/litert-community/Qwen3-0.6B-int4/resolve/01d8620f3233a158edc2aa2c84f5d5e3fa0c02c0/qwen3_0.6b_q4_block32_ekv1280.litertlm",
        "312ce4e6bc0816edf844b9b7e66542648a89440b54822c3581e48a19e9ff5715"
    ),
    DownloadableModel(
        "qwen35-08b-small", "Qwen3.5 0.8B (Compact)", "Qwen", "800M", "Mixed INT4/8", 486539264L,
        1900000000L, "Multilingual", "apache-2.0", 800,
        "https://huggingface.co/litert-community/Qwen3.5-0.8B/resolve/3c9bcc8abb15bb26e89ed2b046b9cc800a606760/Qwen3.5-0.8B_mixed48_h1024.litertlm",
        "61c65dbcaa86461184df1b60a82941c5d3e65fb535411d1b2192ccf222e98b35"
    ),
    DownloadableModel(
        "qwen35-08b-dynamic", "Qwen3.5 0.8B (Dynamic)", "Qwen", "800M", "INT8", 790659072L,
        2100000000L, "Multilingual", "apache-2.0", 800,
        "https://huggingface.co/litert-community/Qwen3.5-0.8B/resolve/3c9bcc8abb15bb26e89ed2b046b9cc800a606760/Qwen3.5-0.8B_dynamic_wi8_afp32.litertlm",
        "63f10ec01fcc6b8fbe36612658593ae99c2b369cada6558f6e18b28ca01824c4"
    ),
    DownloadableModel(
        "qwen35-08b-int8", "Qwen3.5 0.8B (Standard)", "Qwen", "800M", "INT8", 964657152L,
        2400000000L, "Multilingual", "apache-2.0", 800,
        "https://huggingface.co/litert-community/Qwen3.5-0.8B/resolve/3c9bcc8abb15bb26e89ed2b046b9cc800a606760/Qwen3.5-0.8B_int8.litertlm",
        "d6702088983b3a997db5299558a37d2fd924a94daf2b09bd42c4e618c6f694a4"
    ),
    DownloadableModel(
        "qwen25-15b", "Qwen2.5 1.5B Instruct", "Qwen", "1.5B", "INT8", 1597922856L,
        2700000000L, "Multilingual", "apache-2.0", 1500,
        "https://huggingface.co/litert-community/Qwen2.5-1.5B-Instruct/resolve/60257f9f1d00ca1f24cc5ce3b829b4139be1ca2b/Qwen2.5-1.5B-Instruct_multi-prefill-seq_q8_ekv4096.litertlm",
        "c4a9b7289365ab80fe599b844b77ad253eb3c53fb0e5d963d699146a6f01255e"
    ),
    DownloadableModel(
        "qwen3-17b-int4", "Qwen3 1.7B (Compact)", "Qwen", "1.7B", "INT4", 977184032L,
        3200000000L, "Multilingual", "apache-2.0", 1700,
        "https://huggingface.co/litert-community/Qwen3-1.7B/resolve/3e71fdc616e563401dead2e0992fbf39c79390f6/Qwen3-1.7B_dynamic_wi4b32_afp32.litertlm",
        "2a72330b504a6596d53a2c00923c57173b10f1b83e6a541213ffec08d1fc5de8"
    ),
    DownloadableModel(
        "qwen3-17b-int8", "Qwen3 1.7B (Standard)", "Qwen", "1.7B", "INT8", 1754890240L,
        3700000000L, "Multilingual", "apache-2.0", 1700,
        "https://huggingface.co/litert-community/Qwen3-1.7B/resolve/3e71fdc616e563401dead2e0992fbf39c79390f6/Qwen3_1.7B.litertlm",
        "e40599625f3e446d6522674586a40566d6a3a117af608f6e9ea46ac86d326461"
    ),
    DownloadableModel(
        "smollm2-17b", "SmolLM2 1.7B", "Hugging Face", "1.7B", "INT8", 1730949280L,
        3000000000L, "English", "apache-2.0", 1700,
        "https://huggingface.co/litert-community/SmolLM2-1.7B-Instruct/resolve/c0ee765a9f197467ead8f22b9bf7bbeb4e6307c7/SmolLM2-1_7B-Instruct_dynamic_wi8_afp32.litertlm",
        "3c3e693157e2fb92b862b572cff74b7a353f81eb232cef682bf0fcc91855f8f1"
    ),
    DownloadableModel(
        "deepseek-15b", "DeepSeek R1 Distill 1.5B", "DeepSeek", "1.5B", "INT8", 1833451520L,
        3400000000L, "English, Chinese", "mit", 1500,
        "https://huggingface.co/litert-community/DeepSeek-R1-Distill-Qwen-1.5B/resolve/1e4af2ff557cbb7b7ff12ff4b0a7a1fac1f126a5/DeepSeek-R1-Distill-Qwen-1.5B_multi-prefill-seq_q8_ekv4096.litertlm",
        "69b35f01759eed765641ab4af589bbe98131fd2825662a086d9037409b8c1295"
    ),
    DownloadableModel(
        "qwen35-2b", "Qwen3.5 2B", "Qwen", "2B", "INT8", 2119843840L,
        4000000000L, "Multilingual", "apache-2.0", 2000,
        "https://huggingface.co/litert-community/Qwen3.5-2B/resolve/7dbf5953385119cbc7599ce59103f697b6e20108/Qwen3.5-2B_int8.litertlm",
        "c2438cb9c050220e667366b4beeca4daac56e693b226420674f53fc40f007c49"
    ),
    DownloadableModel(
        "gemma4-e2b", "Gemma 4 E2B", "Google", "2B effective", "See model card", 2588147712L,
        4500000000L, "Multilingual", "apache-2.0", 2000,
        "https://huggingface.co/litert-community/gemma-4-E2B-it-litert-lm/resolve/2e12bfd869b2962984f97a1f2a26807316d534cc/gemma-4-E2B-it.litertlm",
        "181938105e0eefd105961417e8da75903eacda102c4fce9ce90f50b97139a63c"
    ),
    DownloadableModel(
        "qwen3-4b", "Qwen3 4B (Compact)", "Qwen", "4B", "Mixed INT4", 2272935936L,
        5000000000L, "Multilingual", "apache-2.0", 4000,
        "https://huggingface.co/litert-community/Qwen3-4B/resolve/69b011704fdc6859cee4413087e4b6487537afbc/qwen3_4b_mixed_int4.litertlm",
        "4877b236f09c0b519958612afeb3c6fc6575c7ce56080d0d3a5406150e0ff9ce"
    ),
    DownloadableModel(
        "qwen35-4b", "Qwen3.5 4B (Compact)", "Qwen", "4B", "Mixed INT4", 2754166784L,
        5800000000L, "Multilingual", "apache-2.0", 4000,
        "https://huggingface.co/litert-community/Qwen3.5-4B/resolve/fbb2224ddec0ae5e4c834547c2e2fc326736477a/Qwen3.5-4B_mixed_int4.litertlm",
        "878e5d1926ecc4930e24c62de43a7038edeeb0c57446231086b139892984a5fd"
    ),
    DownloadableModel(
        "phi4-mini", "Phi-4 Mini Instruct", "Microsoft", "3.8B", "INT8", 3910090752L,
        6000000000L, "Multilingual", "mit", 3800,
        "https://huggingface.co/litert-community/Phi-4-mini-instruct/resolve/56afc01737f19f1b3fc9713be1f9cc859e4684b6/Phi-4-mini-instruct_multi-prefill-seq_q8_ekv4096.litertlm",
        "7764d4deb53800578307be33039476b38a6c370fff71bedb3c0552563e23ab02"
    )
)
