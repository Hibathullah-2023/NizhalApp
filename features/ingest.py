import os
import re
from langchain_community.document_loaders import PyPDFDirectoryLoader
from langchain_text_splitters import RecursiveCharacterTextSplitter
from langchain_huggingface import HuggingFaceEmbeddings
from langchain_community.vectorstores import FAISS
from langchain_core.documents import Document

BASE_DIR = os.path.dirname(os.path.abspath(__file__))
DATA_DIR = os.path.join(BASE_DIR, "data")
INDEX_PATH = os.path.join(BASE_DIR, "faiss_index")

DISTRICT_MAPPING = {
    # Thiruvananthapuram
    "trivandrum": "thiruvananthapuram",
    "thiruvananthapuram": "thiruvananthapuram",
    "thiruvanathapuram": "thiruvananthapuram",
    "vanchiyoor": "thiruvananthapuram",
    "poovachal": "thiruvananthapuram",
    "vellanad": "thiruvananthapuram",
    "punalal": "thiruvananthapuram",
    "shangumughom": "thiruvananthapuram",

    # Kollam
    "kollam": "kollam",
    "quilon": "kollam",
    "chathannoor": "kollam",

    # Pathanamthitta
    "pathanamthitta": "pathanamthitta",
    "pathanmthitta": "pathanamthitta",
    "paranthal": "pathanamthitta",
    "adoor": "pathanamthitta",

    # Alappuzha
    "alappuzha": "alappuzha",
    "allapuzha": "alappuzha",
    "alleppey": "alappuzha",
    "cherthala": "alappuzha",
    "champakulam": "alappuzha",
    "kayamkulam": "alappuzha",

    # Kottayam
    "kottayam": "kottayam",
    "pala": "kottayam",
    "changanacherry": "kottayam",
    "thalayolaparambu": "kottayam",
    "manganam": "kottayam",

    # Idukki
    "idukki": "idukki",
    "iddukki": "idukki",
    "kattappana": "idukki",
    "puliyanmala": "idukki",

    # Ernakulam
    "ernakulam": "ernakulam",
    "ernakulum": "ernakulam",
    "kochi": "ernakulam",
    "cochin": "ernakulam",
    "kolenchery": "ernakulam",
    "pookkattupady": "ernakulam",
    "edathala": "ernakulam",
    "kannamali": "ernakulam",
    "perumbavoor": "ernakulam",

    # Thrissur
    "thrissur": "thrissur",
    "trichur": "thrissur",
    "chalakudy": "thrissur",
    "meloor": "thrissur",
    "irinjalakuda": "thrissur",

    # Palakkad
    "palakkad": "palakkad",
    "palghat": "palakkad",

    # Malappuram
    "malappuram": "malappuram",

    # Kozhikode
    "calicut": "kozhikode",
    "kozhikode": "kozhikode",
    "khozhikode": "kozhikode",
    "velliparamba": "kozhikode",

    # Wayanad
    "wayanad": "wayanad",

    # Kannur
    "kannur": "kannur",
    "cannanore": "kannur",

    # Kasaragod
    "kasaragod": "kasaragod",
    "kasargod": "kasaragod"
}

def ingest_documents():
    if not os.path.exists(DATA_DIR) or not os.listdir(DATA_DIR):
        print(f"Error: Please create a folder named '{DATA_DIR}' and place your Kerala/WHO PDFs inside it.")
        return

    print(f"Loading PDFs from '{DATA_DIR}'...")
    loader = PyPDFDirectoryLoader(DATA_DIR)
    documents = loader.load()
    print(f"Successfully loaded {len(documents)} pages.")

    rehab_docs = [doc for doc in documents if "statewise list of rehab" in doc.metadata.get("source", "").lower()]
    other_docs = [doc for doc in documents if "statewise list of rehab" not in doc.metadata.get("source", "").lower()]

    chunks = []

    # 1. Process general clinical/guideline documents
    print("Splitting general documents into chunks...")
    text_splitter = RecursiveCharacterTextSplitter(
        chunk_size=1500,
        chunk_overlap=300,
        separators=["\n\n", "\n", r"(?<=\. )", " ", ""]
    )
    chunks.extend(text_splitter.split_documents(other_docs))

    # 2. Process rehab document entry-by-entry & filter exclusively for Kerala
    print("Filtering and processing Kerala rehab center entries...")
    kerala_keywords = list(DISTRICT_MAPPING.keys()) + ["kerala"]
    
    if rehab_docs:
        rehab_text = "\n".join([doc.page_content for doc in rehab_docs])
        entries = re.split(r'\n(?=\d+\.\s+)', rehab_text)
        
        base_meta = rehab_docs[0].metadata.copy()
        
        for entry in entries:
            clean_entry = entry.strip()
            entry_lower = clean_entry.lower()
            
            # Keep ONLY entries located in Kerala
            if any(k in entry_lower for k in kerala_keywords):
                matched_districts = set()
                normalized_text = re.sub(r'\s+', '', entry_lower)
                for keyword, canonical in DISTRICT_MAPPING.items():
                    keyword_clean = re.sub(r'\s+', '', keyword)
                    if keyword_clean in normalized_text:
                        matched_districts.add(canonical)
                
                doc_meta = base_meta.copy()
                doc_meta["is_kerala_rehab"] = True
                if matched_districts:
                    doc_meta["districts"] = list(matched_districts)
                
                chunks.append(Document(page_content=clean_entry, metadata=doc_meta))

    print(f"Generated {len(chunks)} total chunks (including Kerala rehab centers).")

    print("Loading local HuggingFace embedding model (all-MiniLM-L6-v2)...")
    embeddings = HuggingFaceEmbeddings(model_name="all-MiniLM-L6-v2")
    
    print("Building FAISS index...")
    vectorstore = FAISS.from_documents(chunks, embeddings)
    
    print(f"Saving FAISS index locally to '{INDEX_PATH}'...")
    vectorstore.save_local(INDEX_PATH)
    print("Ingestion complete! You can now run api.py.")

if __name__ == "__main__":
    os.makedirs(DATA_DIR, exist_ok=True)
    ingest_documents()