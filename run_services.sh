#!/bin/bash
# ─────────────────────────────────────────────────
# RoadVision — Start All Services (Local Dev)
# Run this from the project root: bash run_services.sh
# ─────────────────────────────────────────────────

set -e

PROJECT_ROOT="$(cd "$(dirname "$0")" && pwd)"
echo "=== RoadVision Service Launcher ==="
echo "Project root: $PROJECT_ROOT"

# ── Set up Python venv ──
VENV_DIR="$PROJECT_ROOT/services/.venv"

# If venv exists but is broken (no activate script), recreate it
if [ -d "$VENV_DIR" ] && [ ! -f "$VENV_DIR/bin/activate" ]; then
    echo ">>> Removing broken venv..."
    rm -rf "$VENV_DIR"
fi

if [ ! -d "$VENV_DIR" ]; then
    echo ""
    echo ">>> Creating Python virtual environment..."
    python3 -m venv "$VENV_DIR" || true
fi

# Try services/.venv first, fall back to ml-pipeline/venv
if [ -f "$VENV_DIR/bin/activate" ]; then
    source "$VENV_DIR/bin/activate"
elif [ -f "$PROJECT_ROOT/ml-pipeline/venv/bin/activate" ]; then
    echo ">>> Falling back to ml-pipeline/venv"
    source "$PROJECT_ROOT/ml-pipeline/venv/bin/activate"
else
    echo ">>> WARNING: No venv found, using system Python"
fi
echo ">>> Python: $(python3 --version)"

# ── Install dependencies for all services ──
echo ""
echo ">>> Installing inference-service dependencies..."
pip install -q -r "$PROJECT_ROOT/services/inference-service/requirements.txt"

echo ">>> Installing complaint-service dependencies..."
pip install -q -r "$PROJECT_ROOT/services/complaint-service/requirements.txt"

echo ">>> Installing orchestrator dependencies..."
pip install -q -r "$PROJECT_ROOT/services/orchestrator/requirements.txt"

echo ""
echo "=== All dependencies installed ==="

# ── Create storage dir ──
mkdir -p "$PROJECT_ROOT/storage/detections"

# ── Start services in background ──
echo ""
echo ">>> Starting Inference Service on :8001..."
cd "$PROJECT_ROOT/services/inference-service"
MODEL_PATH="$PROJECT_ROOT/runs/detect/train2/weights/best.pt" \
STORAGE_DIR="$PROJECT_ROOT/storage/detections" \
python3 main.py &
INFERENCE_PID=$!

echo ">>> Starting Complaint Service on :8002..."
cd "$PROJECT_ROOT/services/complaint-service"
COMPLAINT_ADAPTER=mock \
python3 main.py &
COMPLAINT_PID=$!

sleep 3

echo ">>> Starting Orchestrator on :8000..."
cd "$PROJECT_ROOT/services/orchestrator"
INFERENCE_SERVICE_URL=http://localhost:8001 \
COMPLAINT_SERVICE_URL=http://localhost:8002 \
python3 main.py &
ORCHESTRATOR_PID=$!

echo ""
echo "=== All services starting ==="
echo "  Inference:   http://localhost:8001  (PID: $INFERENCE_PID)"
echo "  Complaint:   http://localhost:8002  (PID: $COMPLAINT_PID)"
echo "  Orchestrator: http://localhost:8000 (PID: $ORCHESTRATOR_PID)"
echo ""
echo ">>> Waiting for services to be ready..."
sleep 5

echo ""
echo "=== Health Checks ==="
curl -s http://localhost:8001/v1/health | python3 -m json.tool 2>/dev/null || echo "  Inference: not ready yet"
curl -s http://localhost:8002/v1/health | python3 -m json.tool 2>/dev/null || echo "  Complaint: not ready yet"
curl -s http://localhost:8000/v1/health | python3 -m json.tool 2>/dev/null || echo "  Orchestrator: not ready yet"

echo ""
echo "=== Ready! Test with: ==="
echo "curl -X POST http://localhost:8000/v1/process/image -F 'file=@ml-pipeline/output_detection.jpg' -F 'latitude=28.6139' -F 'longitude=77.209'"
echo ""
echo "Press Ctrl+C to stop all services"

# Wait for any service to exit
wait
