# 芯片后端设计入门讲义 —— 实验环境镜像定义
# 默认直接复用官方预构建镜像：
#   docker pull openroad/orfs@sha256:1293f4c35c3035974dbd9cc4ef9e78796e78ccc28eb513ab1e351f24573c7490
# 本仓库实际测试环境（2026-12-18 核验）：
#   Base image : openroad/orfs@sha256:1293f4c35c3035974dbd9cc4ef9e78796e78ccc28eb513ab1e351f24573c7490 (image id 5bd69fe21821)
#   OpenROAD   : 26Q4-2853-g93e80ffb10 (+GUI)
#   Yosys      : 0.68+post (git sha1 a5af9d690)
#   Python     : /opt/orfs-python/bin/python3 (含 klayout Python API)

FROM openroad/orfs@sha256:1293f4c35c3035974dbd9cc4ef9e78796e78ccc28eb513ab1e351f24573c7490

ENV QT_QPA_PLATFORM=offscreen
WORKDIR /workspace

CMD ["/bin/bash"]
