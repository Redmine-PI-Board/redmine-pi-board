
document.addEventListener("DOMContentLoaded", () => {
  const board = document.querySelector(".pi-board");
  if (!board) return;

  let draggedCard = null;

  board.querySelectorAll(".pi-board-card").forEach((card) => {
    card.addEventListener("dragstart", (event) => {
      draggedCard = card;

      event.dataTransfer.effectAllowed = "move";
      event.dataTransfer.setData("text/plain", "card");
    });

    card.addEventListener("dragend", () => {
      draggedCard = null;

      board.querySelectorAll(".pi-board-cell").forEach((cell) => {
        cell.classList.remove("drag-over");
      });
    });
  });

  board.querySelectorAll(".pi-board-cell").forEach((cell) => {
    cell.addEventListener("dragover", (event) => {
      event.preventDefault();
      cell.classList.add("drag-over");

      event.dataTransfer.dropEffect = "move";
    });

    cell.addEventListener("dragleave", (event) => {
      if (!cell.contains(event.relatedTarget)) {
        cell.classList.remove("drag-over");
      }
    });

    cell.addEventListener("drop", (event) => {
      event.preventDefault();
      cell.classList.remove("drag-over");

      if (!draggedCard) return;

      cell.appendChild(draggedCard);

      console.log("Neue Position:", {
        lane: cell.dataset.lane,
        week: Number(cell.dataset.week)
      });
    });
  });
});
