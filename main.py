#!/usr/bin/env python3
import os
import sys
import shutil
import argparse
import re
from rich.console import Console
from rich.table import Table
from rich.panel import Panel
from rich.progress import Progress, SpinnerColumn, BarColumn, TextColumn, TimeRemainingColumn
from oreilly_client import OreillyClient
from epub_builder import EpubBuilder
from auth_manager import AuthManager
from kindle_integration import KindleIntegration

console = Console()

def get_kindle_mount_path(configured_paths: list) -> str | None:
    """Detect if Kindle is connected and mounted."""
    for path in configured_paths:
        if os.path.exists(path) and os.path.isdir(path):
            return path
    return None

def sanitize_filename(name: str) -> str:
    """Sanitize string to be safe for filenames on all OS/Kindle."""
    clean = re.sub(r'[\\/*?:"<>|]', "", name)
    clean = re.sub(r'\s+', " ", clean).strip()
    return clean[:100]

def handle_auth(config_path: str = "config.json"):
    """Explicit command to scan browsers and authenticate."""
    console.print("\n[bold cyan]🔑 Autenticação Automática O'Reilly[/bold cyan]")
    auth_mgr = AuthManager(config_path=config_path)

    with console.status("[bold green]Verificando autenticação e navegadores...[/bold green]"):
        try:
            jwt, cookies = auth_mgr.get_valid_auth(auto_open_browser=True)
            console.print(Panel(
                f"[bold green]✓ Autenticado com sucesso![/bold green]\n"
                f"[white]Token/Sessão salvo em:[/white] [cyan]{config_path}[/cyan]\n"
                f"[dim]Cookies ativos: {', '.join(cookies.keys())}[/dim]",
                title="[bold green]Sessão Ativa[/bold green]",
                border_style="green"
            ))
        except Exception as e:
            console.print(f"[bold red]Erro ao autenticar:[/bold red] {e}")

def search_interactive(client: OreillyClient) -> str | None:
    """Interactive search UI for books."""
    console.print("\n[bold cyan]🔍 Catálogo da O'Reilly Learning[/bold cyan]")
    query = console.input("[bold yellow]Digite o nome do livro ou assunto (ex: Python, Rust, Kubernetes): [/bold yellow]").strip()
    if not query:
        return None

    with console.status("[bold green]Buscando no acervo da O'Reilly...[/bold green]"):
        try:
            res = client.search(query, limit=10)
        except Exception as e:
            console.print(f"[bold red]Erro ao buscar:[/bold red] {e}")
            return None

    results = res.get("results", [])
    if not results:
        console.print("[yellow]Nenhum livro encontrado para esta busca.[/yellow]")
        return None

    table = Table(title=f"Resultados para: '{query}'", show_header=True, header_style="bold magenta")
    table.add_column("#", style="dim", width=4, justify="center")
    table.add_column("Título", style="bold white")
    table.add_column("Autor(es)", style="cyan")
    table.add_column("ISBN / ID", style="green", width=16)

    for i, item in enumerate(results, 1):
        authors = ", ".join(item.get("authors", [])) or "Desconhecido"
        book_id = item.get("archive_id") or item.get("identifier") or item.get("isbn") or "N/A"
        table.add_row(str(i), item.get("title", "Sem título"), authors, str(book_id))

    console.print(table)
    
    choice = console.input("\n[bold yellow]Escolha o número do livro para baixar (ou 'q' para sair): [/bold yellow]").strip()
    if choice.lower() == 'q' or not choice.isdigit():
        return None

    idx = int(choice) - 1
    if 0 <= idx < len(results):
        selected = results[idx]
        return selected.get("archive_id") or selected.get("identifier") or selected.get("isbn")
    else:
        console.print("[bold red]Opção inválida.[/bold red]")
        return None

def download_book(book_id_or_url: str, config_path: str = "config.json", open_reader: bool = True):
    """Download a book and package as EPUB."""
    try:
        client = OreillyClient(config_path=config_path)
    except Exception as e:
        console.print(f"[bold red]Erro de inicialização:[/bold red] {e}")
        return

    builder = EpubBuilder(client)
    book_id = client.extract_book_id(book_id_or_url)

    with console.status(f"[bold green]Obtendo informações do livro ({book_id})...[/bold green]"):
        try:
            meta = client.get_book_metadata(book_id)
        except Exception as e:
            console.print(f"[bold red]Erro ao carregar livro:[/bold red] {e}")
            return

    title = meta.get("title", "Livro OReilly")
    authors = ", ".join(meta.get("authors", [])) or "O'Reilly Media"
    
    console.print(Panel(
        f"[bold white]{title}[/bold white]\n"
        f"[cyan]Autor(es):[/cyan] {authors}\n"
        f"[green]ID/ISBN:[/green] {book_id}",
        title="[bold green]📖 Livro Selecionado[/bold green]",
        border_style="green"
    ))

    # Determine output path: If on Kindle, default to /mnt/us/documents/Oreilly/
    import json
    cfg = {}
    if os.path.exists(config_path):
        with open(config_path, "r", encoding="utf-8") as f:
            cfg = json.load(f)

    if KindleIntegration.is_kindle():
        output_dir = "/mnt/us/documents/Oreilly"
    else:
        output_dir = cfg.get("output_dir", "./downloads")
        
    os.makedirs(output_dir, exist_ok=True)
    
    filename = f"{sanitize_filename(title)}.epub"
    epub_target_path = os.path.join(output_dir, filename)

    console.print(f"[bold blue]Iniciando download concorrente e montagem do EPUB...[/bold blue]")

    with Progress(
        SpinnerColumn(),
        TextColumn("[progress.description]{task.description}"),
        BarColumn(),
        TextColumn("[progress.percentage]{task.percentage:>3.0f}%"),
        TimeRemainingColumn(),
        console=console
    ) as progress:
        task = progress.add_task("[cyan]Baixando capítulos...", total=100)

        def progress_cb(current, total, chapter_name):
            pct = int((current / total) * 100)
            clean_chap = (chapter_name[:30] + '...') if len(chapter_name) > 30 else chapter_name
            progress.update(task, completed=pct, description=f"[cyan]{clean_chap}")

        try:
            builder.build_epub(book_id, epub_target_path, progress_callback=progress_cb)
            progress.update(task, completed=100, description="[bold green]✓ EPUB gerado com sucesso!")
        except Exception as e:
            console.print(f"\n[bold red]Erro durante a geração do EPUB:[/bold red] {e}")
            return

    size_mb = os.path.getsize(epub_target_path) / (1024 * 1024)
    console.print(f"\n[bold green]🎉 Sucesso![/bold green] Arquivo salvo em: [bold yellow]{epub_target_path}[/bold yellow] ({size_mb:.2f} MB)")

    # Check Kindle Auto Copy (when running from PC with Kindle plugged in)
    if not KindleIntegration.is_kindle() and cfg.get("kindle_auto_copy", True):
        mount_paths = cfg.get("kindle_mount_paths", [])
        kindle_path = get_kindle_mount_path(mount_paths)
        if kindle_path:
            os.makedirs(kindle_path, exist_ok=True)
            dest_file = os.path.join(kindle_path, filename)
            shutil.copy2(epub_target_path, dest_file)
            console.print(f"[bold magenta]📲 Kindle detectado via USB![/bold magenta] Livro copiado para: [bold green]{dest_file}[/bold green]")
            epub_target_path = dest_file
        else:
            console.print("[dim]Kindle não conectado via USB. O livro está disponível na pasta ./downloads/[/dim]")

    # Launch KOReader if requested or if on Kindle
    if open_reader:
        if KindleIntegration.is_kindle():
            console.print(f"[bold magenta]📖 Abrindo automaticamente no KOReader...[/bold magenta]")
            KindleIntegration.launch_in_koreader(epub_target_path)

def main():
    parser = argparse.ArgumentParser(description="Oreilly Kindle Downloader / Sync (KOReader Edition)")
    parser.add_argument("target", nargs="?", help="URL, ISBN ou ID do livro na O'Reilly, ou 'auth' para autenticar")
    parser.add_argument("--config", default="config.json", help="Caminho do arquivo config.json")
    parser.add_argument("--no-open", action="store_true", help="Não abrir no KOReader automaticamente após o download")
    
    args = parser.parse_args()

    console.print("""[bold cyan]
╔═══════════════════════════════════════════════════╗
║          📚 O'Reilly Kindle Sync / Reader         ║
║         Otimizado para E-Ink & KOReader           ║
╚═══════════════════════════════════════════════════╝[/bold cyan]""")

    open_reader = not args.no_open

    if args.target == "auth":
        handle_auth(config_path=args.config)
    elif args.target:
        download_book(args.target, config_path=args.config, open_reader=open_reader)
    else:
        try:
            client = OreillyClient(config_path=args.config)
        except Exception as e:
            console.print(f"[bold red]Erro ao inicializar cliente:[/bold red] {e}")
            return

        book_id = search_interactive(client)
        if book_id:
            download_book(book_id, config_path=args.config, open_reader=open_reader)

if __name__ == "__main__":
    main()
